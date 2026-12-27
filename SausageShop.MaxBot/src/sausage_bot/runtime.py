"""One process per bot. Business idempotency is enforced again in PostgreSQL."""

import asyncio
import logging
import time
from collections import OrderedDict
from datetime import UTC, datetime
from typing import Any

from .clients import ApiError
from .config import Settings

log = logging.getLogger("sausage.worker")


def field(value: Any, limit: int = 200) -> str:
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise ValueError("invalid field")
    return value


def normalize(u: dict, group: int | None) -> dict | None:
    kind = u["update_type"]
    if kind not in ("bot_started", "message_created", "message_callback"):
        return None
    started = kind == "bot_started"
    callback = u["callback"] if kind == "message_callback" else None
    if kind == "message_callback" and not isinstance(callback, dict):
        raise ValueError("callback")
    message = {} if started else u["message"]
    user = u["user"] if started else callback["user"] if callback is not None else message["sender"]
    uid = user["user_id"]
    if user.get("is_bot") or type(uid) is not int or not 0 < uid < 2**63:
        return None
    target = {"chat_type": "dialog"} if started else message["recipient"]
    if target["chat_type"] == "dialog":
        chat = uid
    elif group is not None and target["chat_type"] == "chat" and target["chat_id"] == group:
        chat = group
    else:
        return None
    ts = u["timestamp"]
    if type(ts) is not int or ts <= 0 or ts > (time.time() + 120) * 1000:
        raise ValueError("timestamp")
    event: dict[str, Any] = {
        "eventType": kind,
        "userId": uid,
        "chatId": chat,
        "timestamp": datetime.fromtimestamp(ts / 1000, UTC).isoformat(),
    }
    if started:
        return dict(
            event,
            messageId=f"start-{ts}",
            text="/start",
            payload="catalog" if u.get("payload") == "catalog" else "",
        )
    body = message["body"]
    event["messageId"] = field(body["mid"])
    if callback is not None:
        event.update(
            callbackId=field(callback["callback_id"]), payload=field(callback["payload"], 1024)
        )
    else:
        text = body.get("text") or ""
        if chat == group and not text.lstrip().casefold().startswith("заказ:"):
            return None
        if not isinstance(text, str) or len(text) > 4000:
            raise ValueError("message")
        name = user.get("name") or user.get("first_name") or "Покупатель"
        event.update(text=text, displayName=field(name, 1024)[:150])
    return event


class Runtime:
    def __init__(self, config: Settings, backend: Any, client: Any, dialog: Any):
        self.config = config
        self.backend = backend
        self.client = client
        self.dialog = dialog
        self.seen: OrderedDict[tuple, float] = OrderedDict()
        self.sent: OrderedDict[int, None] = OrderedDict()
        self.locks = [asyncio.Lock() for _ in range(64)]
        self.last_event = self.last_send = self.last_claim = self.last_poll = 0.0
        self.errors = self.pending = self.repeats = 0
        self.stop = asyncio.Event()
        self.limit = asyncio.Semaphore(4)

    async def handle(self, update: dict) -> None:
        try:
            e = normalize(update, self.config.max_allowed_chat_id)
        except (ValueError, TypeError, KeyError, AttributeError, OverflowError, OSError) as exc:
            raise ValueError("invalid update") from exc
        if not e:
            return
        key = (e["chatId"], e["userId"], e["eventType"], e.get("callbackId") or e["messageId"])
        async with self.locks[e["userId"] % 64]:
            start = time.monotonic()
            if self.seen.get(key, 0) > start:
                self.repeats += 1
                return
            async with asyncio.timeout(22):
                await self.dialog.handle(e)
            self.last_event = time.time()
            self.seen[key] = start + 3600
            if len(self.seen) > 8192:
                self.seen.popitem(last=False)
            log.info("event=%s ms=%d", e["eventType"], 1000 * (time.monotonic() - start))

    async def deliver(self, n: dict) -> None:
        until = datetime.fromisoformat(n["until"]).timestamp()
        remaining = until - time.time() - 5
        if remaining <= 0:
            return
        ident = n["id"]
        result: dict[str, Any] = {"lease": n["lease"], "success": False}
        try:
            if ident not in self.sent:
                async with asyncio.timeout(min(remaining, 45)):
                    await self.dialog.notify(n)
                self.sent[ident] = None
                if len(self.sent) > 4096:
                    self.sent.popitem(last=False)
                self.last_send = time.time()
            result["success"] = True
        except ApiError as exc:
            result.update(error=f"max_{exc.status}", permanent=exc.status in (403, 404, 410))
            if exc.retry_after > 0:
                await asyncio.sleep(min(exc.retry_after, max(0, until - time.time() - 6)))
        except (
            TimeoutError,
            OSError,
            ValueError,
            TypeError,
            KeyError,
            RuntimeError,
            AttributeError,
        ) as exc:
            result.update(error="delivery_error")
            log.warning("delivery=%s", type(exc).__name__)
        self.errors += int(not result["success"])
        log.info("send=%s attempt=%s", result["success"], n.get("attempts"))
        if until > time.time():
            await self.backend.request("POST", f"/outbox/{ident}/result", result)

    async def batch(self) -> None:
        notices = await self.backend.request("POST", "/outbox/claim", {})
        self.last_claim = time.time()
        self.pending = len(notices)
        groups: dict[int, list] = {}
        for n in notices:
            groups.setdefault(n["target"], []).append(n)

        async def send_group(rows: list) -> None:
            async with self.limit:
                for n in rows:
                    try:
                        await self.deliver(n)
                    except (
                        ApiError,
                        TimeoutError,
                        OSError,
                        ValueError,
                        TypeError,
                        KeyError,
                        RuntimeError,
                        AttributeError,
                    ) as exc:
                        self.errors += 1
                        log.warning("ack=%s", type(exc).__name__)
                    finally:
                        self.pending -= 1

        await asyncio.gather(*(send_group(rows) for rows in groups.values()))

    async def poll(self) -> None:
        directory = self.config.state_dir
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / "marker"
        marker = int(path.read_text()) if path.exists() else None
        data = await self.client.updates(marker)
        for u in data["updates"]:
            try:
                await self.handle(u)
            except ValueError:
                log.warning("invalid update skipped")
            except ApiError as exc:
                if exc.status not in (400, 403, 404, 410, 422):
                    raise
                log.warning("discarded update status=%d", exc.status)
        if data.get("marker") is not None:
            tmp = path.with_suffix(".tmp")
            tmp.write_text(str(int(data["marker"])))
            tmp.replace(path)
        self.last_poll = time.time()

    async def worker(self, polling: bool = False) -> None:
        delay = 1.0
        while not self.stop.is_set():
            try:
                if polling:
                    await self.poll()
                else:
                    await self.batch()
                pause = 0.1 if polling else self.config.outbox_poll_interval
                delay = 1
            except (
                ApiError,
                TimeoutError,
                OSError,
                ValueError,
                TypeError,
                KeyError,
                RuntimeError,
                AttributeError,
            ) as exc:
                self.errors += 1
                log.warning(
                    "worker=%s failure=%s retry=%s",
                    "poll" if polling else "outbox",
                    type(exc).__name__,
                    delay,
                )
                pause = delay
                delay = min(30, delay * 2)
            try:
                await asyncio.wait_for(self.stop.wait(), pause)
            except TimeoutError:
                pass
