"""MAX service entrypoint. No public admin routes or testing endpoints."""

import asyncio
import hmac
import json
import logging
import secrets
import time
from collections import deque
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path

import httpx
import uvicorn
from fastapi import FastAPI, Request, Response
from fastapi.responses import JSONResponse

from .clients import ApiError, BackendClient, MaxClient
from .config import Settings, load
from .dialog import Dialog
from .network import transport
from .runtime import Runtime

log = logging.getLogger("sausage.server")


def simulator(capture: bool) -> httpx.MockTransport:
    def respond(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/me":
            return httpx.Response(
                200, json={"user_id": 555, "is_bot": True, "username": "shop_test_bot"}
            )
        if request.url.path == "/messages" and request.method in ("POST", "PUT"):
            mid = request.url.params.get("message_id") or "mid." + secrets.token_hex(8)
            if capture:
                # Only test fixtures, in an isolated tmpfs. No HTTP access.
                data = {
                    "mid": mid,
                    "target": request.url.params.get("user_id")
                    or request.url.params.get("chat_id"),
                    "body": json.loads(request.content),
                }
                with Path("/tmp/fixture.jsonl").open("a", encoding="utf-8") as f:
                    f.write(json.dumps(data) + "\n")
            return httpx.Response(200, json={"success": True, "message": {"body": {"mid": mid}}})
        if request.url.path in ("/answers", "/messages") or request.url.path.endswith("/pin"):
            return httpx.Response(200, json={"success": True})
        return httpx.Response(404)

    return httpx.MockTransport(respond)


def create(cfg: Settings) -> FastAPI:
    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        mock = cfg.bot_mode == "mock"
        async with (
            httpx.AsyncClient(
                base_url=cfg.backend_base_url, trust_env=False, timeout=cfg.http_timeout
            ) as internal,
            httpx.AsyncClient(
                base_url="https://max.invalid" if mock else "https://platform-api2.max.ru",
                trust_env=False,
                transport=simulator(cfg.mock_capture) if mock else transport(cfg),
                timeout=cfg.http_timeout,
            ) as external,
        ):
            backend = BackendClient(internal, cfg.backend_bot_key.get_secret_value())
            client = MaxClient(
                external, cfg.max_bot_token.get_secret_value() or secrets.token_hex(32)
            )
            me = await client.me()
            if cfg.bot_mode == "polling" and (await client.subscriptions())["subscriptions"]:
                raise RuntimeError("Уже подключён Webhook. Опрос не запущен.")
            dialog = Dialog(
                backend,
                client,
                cfg.callback_secret.get_secret_value(),
                cfg.contacts,
                cfg.max_allowed_chat_id,
                username=me.get("username") or "",
                pin=cfg.pin_announcements,
                timezone=cfg.business_timezone,
            )
            runtime = Runtime(cfg, backend, client, dialog)
            app.state.service = runtime
            jobs = []
            if cfg.outbox_enabled:
                jobs.append(asyncio.create_task(runtime.worker()))
            if cfg.bot_mode == "polling":
                jobs.append(asyncio.create_task(runtime.worker(True)))
            log.info("started mode=%s outbox=%s", cfg.bot_mode, cfg.outbox_enabled)
            try:
                yield
            finally:
                runtime.stop.set()
                if jobs:
                    _, pending = await asyncio.wait(jobs, timeout=8)
                    for job in pending:
                        job.cancel()
                    await asyncio.gather(*jobs, return_exceptions=True)

    app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
    requests: deque[float] = deque()

    @app.get("/health")
    async def live() -> dict:
        return {"alive": True}

    @app.get("/health/ready")
    async def ready() -> Response:
        service: Runtime = app.state.service
        ok = await service.backend.ready()
        now = time.time()
        worker = not cfg.outbox_enabled or now - service.last_claim < max(
            135, cfg.outbox_poll_interval * 3
        )
        polling = cfg.bot_mode != "polling" or now - service.last_poll < 120
        return JSONResponse(
            {
                "backend": ok,
                "mode": cfg.bot_mode,
                "outboxEnabled": cfg.outbox_enabled,
                "pollingEnabled": cfg.bot_mode == "polling",
                "outbox": worker,
                "polling": polling,
                "errors": service.errors,
                "inFlight": service.pending,
                "lastEvent": service.last_event,
                "lastSent": service.last_send,
                "duplicates": service.repeats,
            },
            status_code=200 if ok and worker and polling else 503,
            headers={"Cache-Control": "no-store"},
        )

    @app.post("/webhooks/max")
    async def hook(request: Request) -> Response:
        if cfg.bot_mode == "polling":
            return Response(status_code=404)
        supplied = request.headers.get("x-max-bot-api-secret", "")
        if not supplied.isascii() or not hmac.compare_digest(
            supplied, cfg.max_webhook_secret.get_secret_value()
        ):
            return Response(status_code=403)
        if (
            request.headers.get("content-type", "").split(";")[0].strip().lower()
            != "application/json"
        ):
            return Response(status_code=415)
        now = time.monotonic()
        while requests and requests[0] <= now - 10:
            requests.popleft()
        if len(requests) >= 120:
            return Response(status_code=429, headers={"Retry-After": "10"})
        requests.append(now)
        raw = bytearray()
        try:
            async with asyncio.timeout(25):
                async for chunk in request.stream():
                    if len(raw) + len(chunk) > 131072:
                        return Response(status_code=413)
                    raw.extend(chunk)
                await app.state.service.handle(json.loads(raw))
        except (ValueError, RecursionError):
            return Response(status_code=400)
        except ApiError as exc:
            log.warning("event failure status=%s", exc.status)
            return Response(status_code=503)
        except (TimeoutError, OSError, TypeError, KeyError, RuntimeError) as exc:
            log.warning("event failure type=%s", type(exc).__name__)
            return Response(status_code=503)
        return Response(status_code=200)

    return app


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s %(message)s")
    for name in ("httpx", "httpcore", "uvicorn.access"):
        logging.getLogger(name).setLevel(logging.WARNING)
    try:
        config = load()
    except (OSError, ValueError, KeyError):
        raise SystemExit(
            "Проверьте режим, группу, секреты, часовой пояс и параметры TLS."
        ) from None
    uvicorn.run(
        create(config),
        host=config.webhook_host,
        port=config.webhook_port,
        ssl_certfile=str(config.tls_cert) if config.tls_cert else None,
        ssl_keyfile=str(config.tls_key) if config.tls_key else None,
        access_log=False,
        server_header=False,
        limit_concurrency=64,
        timeout_graceful_shutdown=26,
    )
