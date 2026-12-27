"""Клиенты двух независимых API. Соединения открывает и закрывает приложение."""

import asyncio
import logging
import math
import re
import time
from datetime import UTC, datetime
from email.utils import parsedate_to_datetime
from typing import Any
from urllib.parse import urlsplit
from uuid import uuid4

import httpx

type Object = dict[str, Any]
type Buttons = list[list[tuple[str, str]]]

log = logging.getLogger(__name__)


class ApiError(Exception):
    """Безопасное представление сбоя без URL, токенов и тела HTTP-запроса."""

    def __init__(self, status: int, detail: str = "", retry_after: float = 0):
        self.status = status
        self.detail = detail
        self.retry_after = retry_after
        super().__init__(f"HTTP {status}")


def _delay(value: str) -> float:
    try:
        seconds = float(value)
        return max(0, seconds) if math.isfinite(seconds) else 0
    except ValueError:
        try:
            return max(0, (parsedate_to_datetime(value) - datetime.now(UTC)).total_seconds())
        except (ValueError, TypeError, OverflowError):
            return 0


async def _call(
    http: httpx.AsyncClient,
    method: str,
    path: str,
    headers: dict[str, str],
    body: Object | None = None,
    params: Object | None = None,
    *,
    backend: bool = False,
) -> Any:
    trace = uuid4().hex
    timeout = httpx.Timeout(http.timeout)
    if path == "/updates":
        timeout.read = 25.0
    retries = 2 if method == "GET" and path not in ("/updates", "/health/ready") else 0
    for attempt in range(retries + 1):
        start = time.monotonic()
        try:
            response = await http.request(
                method,
                path,
                params=params,
                json=body,
                headers={**headers, "X-Correlation-ID": trace},
                follow_redirects=False,
                timeout=timeout,
            )
        except httpx.HTTPError:
            error = ApiError(503)
        else:
            if response.is_success:
                if path == "/health/ready":
                    return True
                try:
                    data = response.json()
                except (ValueError, RecursionError):
                    raise ApiError(502) from None
                if not isinstance(data, (dict, list)):
                    raise ApiError(502)
                return data
            detail = ""
            if backend and response.status_code in {409, 422}:
                try:
                    problem = response.json()
                except (ValueError, RecursionError):
                    problem = None
                if isinstance(problem, dict) and isinstance(problem.get("detail"), str):
                    detail = problem["detail"][:240]
            error = ApiError(
                response.status_code, detail, _delay(response.headers.get("Retry-After", ""))
            )
        log.warning(
            "api=%s trace=%s status=%s ms=%d attempt=%d",
            "backend" if backend else "max",
            trace,
            error.status,
            (time.monotonic() - start) * 1000,
            attempt + 1,
        )
        if (
            attempt >= retries
            or error.status not in {408, 429, 500, 502, 503, 504}
            or error.retry_after > 2
        ):
            raise error
        await asyncio.sleep(max(0.2 * 2**attempt, error.retry_after))


class BackendClient:
    def __init__(self, http: httpx.AsyncClient, key: str):
        self.http = http
        self._headers = {"X-Bot-Key": key}

    async def ready(self) -> bool:
        try:
            await _call(self.http, "GET", "/health/ready", {}, backend=True)
        except ApiError:
            return False
        return True

    async def request(self, method: str, path: str, body: Object | None = None) -> Any:
        if not re.fullmatch(r"/[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*", path):
            raise ApiError(400)
        data = await _call(
            self.http, method, "/internal/v1/max" + path, self._headers, body, backend=True
        )
        if path == "/outbox/claim" or path.endswith("/orders"):
            if not isinstance(data, list) or not all(isinstance(item, dict) for item in data):
                raise ApiError(502)
        elif (
            not isinstance(data, dict)
            or path in {"/catalog", "/current-pool"}
            and not isinstance(data.get("products"), list)
        ):
            raise ApiError(502)
        return data


def _button(text: str, action: str) -> dict[str, str]:
    if not 1 <= len(text) <= 128:
        raise ApiError(400)
    if action.startswith("https://max.ru/") and len(action) <= 2048:
        return {"type": "link", "text": text, "url": action}
    if not 1 <= len(action) <= 1024 or "://" in action:
        raise ApiError(400)
    return {"type": "callback", "text": text, "payload": action}


def _message(text: str, buttons: Buttons | None, image_url: str | None = None) -> Object:
    if not 1 <= len(text) <= 4000:
        raise ApiError(400)
    attachments: list[Object] = []
    if image_url:
        try:
            url = urlsplit(image_url)
            if url.scheme == "https" and url.hostname and not url.username and not url.password:
                attachments.append({"type": "image", "payload": {"url": image_url}})
        except ValueError:
            pass
    if buttons:
        if len(buttons) > 30:
            raise ApiError(400)
        keyboard = []
        for row in buttons:
            if not 1 <= len(row) <= 7:
                raise ApiError(400)
            keys = [_button(*item) for item in row]
            if len(keys) > 3 and any(item["type"] == "link" for item in keys):
                raise ApiError(400)
            keyboard.append(keys)
        attachments.append({"type": "inline_keyboard", "payload": {"buttons": keyboard}})
    return {"text": text, "attachments": attachments}


class MaxClient:
    def __init__(self, http: httpx.AsyncClient, token: str):
        self.http = http
        self._headers = {"Authorization": token}
        self._next: dict[int | str, float] = {}
        self._global = 0.0

    async def _pace(self, target: int | str | None) -> None:
        # В одном процессе операции до await выполняются атомарно.
        now = time.monotonic()
        if len(self._next) > 1024:
            self._next = {k: v for k, v in self._next.items() if v > now}
        slot = max(self._global, now)
        if target is not None:
            slot = max(slot, self._next.get(target, 0))
            self._next[target] = slot + 0.51
        # Занятый чат не блокирует остальные.
        if slot > now:
            await asyncio.sleep(slot - now)
        now = time.monotonic()
        slot = max(self._global, now)
        self._global = slot + 0.04
        if slot > now:
            await asyncio.sleep(slot - now)

    async def _request(
        self,
        method: str,
        path: str,
        params: Object | None = None,
        body: Object | None = None,
        target: int | str | None = None,
    ) -> Object:
        await self._pace(target)
        data = await _call(self.http, method, path, self._headers, body, params)
        if not isinstance(data, dict):
            raise ApiError(502)
        if (
            method != "GET"
            and not (method == "POST" and path == "/messages")
            and data.get("success") is not True
        ):
            raise ApiError(502)
        return data

    async def me(self) -> Object:
        data = await self._request("GET", "/me")
        if type(data.get("user_id")) is not int:
            raise ApiError(502)
        return data

    async def subscriptions(self) -> Object:
        data = await self._request("GET", "/subscriptions")
        if not isinstance(data.get("subscriptions"), list):
            raise ApiError(502)
        return data

    async def updates(self, marker: int | None) -> Object:
        params = {"limit": 50, "timeout": 20}
        if marker is not None:
            params["marker"] = marker
        data = await self._request("GET", "/updates", params)
        if (
            not isinstance(data.get("updates"), list)
            or "marker" not in data
            or (data["marker"] is not None and type(data["marker"]) is not int)
        ):
            raise ApiError(502)
        return data

    async def send(
        self,
        chat_id: int,
        text: str,
        buttons: Buttons | None = None,
        image_url: str | None = None,
        reply_to: str | None = None,
    ) -> Object:
        if not chat_id:
            raise ApiError(400)
        params = {"user_id" if chat_id > 0 else "chat_id": chat_id}
        body = _message(text, buttons, image_url)
        if reply_to:
            body["link"] = {"type": "reply", "mid": reply_to}
        data = await self._request("POST", "/messages", params, body, chat_id)
        if not isinstance(data.get("message"), dict):
            raise ApiError(502)
        return data

    async def answer(self, callback_id: str, text: str) -> Object:
        return await self._request(
            "POST", "/answers", {"callback_id": callback_id}, {"notification": text}, "answer"
        )

    async def edit(self, message_id: str, text: str, buttons: Buttons | None = None) -> Object:
        return await self._request(
            "PUT", "/messages", {"message_id": message_id}, _message(text, buttons), "edit"
        )

    async def delete(self, message_id: str) -> Object:
        return await self._request(
            "DELETE", "/messages", {"message_id": message_id}, target="delete"
        )

    async def pin(self, chat_id: int, message_id: str) -> Object:
        return await self._request(
            "PUT",
            f"/chats/{chat_id}/pin",
            body={"message_id": message_id, "notify": False},
            target=chat_id,
        )
