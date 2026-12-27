import json
import secrets
from uuid import UUID

import httpx
import pytest

from sausage_bot.clients import ApiError, BackendClient, MaxClient


def session(handler):
    return httpx.AsyncClient(
        base_url="https://invalid.example",
        transport=httpx.MockTransport(handler),
        follow_redirects=True,
    )


async def test_max_methods():
    token = secrets.token_hex(24)
    calls = []

    def handler(req):
        calls.append(req)
        assert req.headers["authorization"] == token
        assert token not in str(req.url)
        assert "x-bot-key" not in req.headers
        result = {
            "/messages": {"message": {"body": {"mid": "m.2"}}}
            if req.method == "POST"
            else {"success": True},
            "/me": {"user_id": 42, "is_bot": True},
            "/updates": {"updates": [], "marker": 32},
            "/subscriptions": {"subscriptions": []},
        }
        return httpx.Response(200, json=result.get(req.url.path, {"success": True}))

    async with session(handler) as http:
        m = MaxClient(http, token)
        assert (await m.me())["user_id"] == 42
        assert (await m.subscriptions())["subscriptions"] == []
        assert (await m.updates(31))["marker"] == 32
        assert calls[-1].url.params["marker"] == "31"
        await m.updates(None)
        assert "marker" not in calls[-1].url.params
        msg = await m.send(
            -20,
            "Ответ",
            [[("Да", "confirm"), ("Меню", "https://max.ru/example")]],
            "https://example.org/a.jpg",
            "m.1",
        )
        assert msg["message"]["body"]["mid"] == "m.2"
        assert dict(calls[-1].url.params) == {"chat_id": "-20"}
        body = json.loads(calls[-1].content)
        assert body["link"] == {"type": "reply", "mid": "m.1"}
        assert body["attachments"][0] == {
            "type": "image",
            "payload": {"url": "https://example.org/a.jpg"},
        }
        assert body["attachments"][1]["payload"]["buttons"] == [
            [
                {"type": "callback", "text": "Да", "payload": "confirm"},
                {"type": "link", "text": "Меню", "url": "https://max.ru/example"},
            ]
        ]
        await m.send(112, "Товар")
        assert dict(calls[-1].url.params) == {"user_id": "112"}
        await m.answer("cb", "Принято")
        assert calls[-1].url.params["callback_id"] == "cb"
        assert json.loads(calls[-1].content) == {"notification": "Принято"}
        await m.pin(-20, "m.2")
        assert calls[-1].url.path == "/chats/-20/pin"
        assert json.loads(calls[-1].content)["message_id"] == "m.2"
        await m.edit("m.2", "Готово")
        assert calls[-1].method == "PUT" and calls[-1].url.params["message_id"] == "m.2"
        assert json.loads(calls[-1].content)["attachments"] == []
        await m.delete("m.2")
        assert calls[-1].method == "DELETE"


async def test_backend_contract_and_retry():
    key = secrets.token_hex(24)
    calls = []

    def handler(req):
        calls.append(req)
        if req.url.path == "/health/ready":
            return httpx.Response(200)
        assert req.headers["x-bot-key"] == key
        assert "authorization" not in req.headers
        assert UUID(req.headers["x-correlation-id"])
        if len(calls) == 1:
            raise httpx.ReadTimeout("private message")
        if req.url.path.endswith("/catalog"):
            return httpx.Response(200, json={"poolId": 12, "products": []})
        return httpx.Response(200, json=[])

    async with session(handler) as http:
        b = BackendClient(http, key)
        assert (await b.request("GET", "/catalog"))["poolId"] == 12
        assert len(calls) == 2
        assert calls[0].headers["x-correlation-id"] == calls[1].headers["x-correlation-id"]
        assert await b.request("POST", "/outbox/claim", {}) == []
        assert calls[-1].url.path == "/internal/v1/max/outbox/claim"
        assert await b.ready()
        with pytest.raises(ApiError):
            await b.request("GET", "/../../../api/v1/orders")


@pytest.mark.parametrize("status", [307, 429, 500, 502, 504])
async def test_delivery_never_repeated_on_ambiguous_response(status):
    secret = secrets.token_hex(24)
    requests = []

    def handler(req):
        requests.append(req)
        return httpx.Response(
            status,
            headers={"Retry-After": "13", "Location": "https://redirect.invalid/"},
            json={"detail": secret},
        )

    async with session(handler) as http:
        with pytest.raises(ApiError) as err:
            await MaxClient(http, secret).send(31, "Тест")
        assert len(requests) == 1
        assert err.value.status == status
        assert secret not in str(err.value) + err.value.detail
        if status == 429:
            assert err.value.retry_after == 13


async def test_invalid_requests_and_responses():
    calls = []

    def handler(req):
        calls.append(req)
        return httpx.Response(200, json={"success": False})

    async with session(handler) as http:
        m = MaxClient(http, secrets.token_hex(24))
        for text, buttons in [
            ("X" * 4001, None),
            ("Тест", [[("A", "b")] * 8]),
            ("Тест", [[("A", "b" * 1025)]]),
        ]:
            with pytest.raises(ApiError):
                await m.send(111, text, buttons)
        assert not calls
        with pytest.raises(ApiError):
            await m.answer("test", "OK")
        with pytest.raises(ApiError):
            await m.updates(None)


async def test_configured_network_timeout_and_long_polling_grace():
    seen = []

    def handler(req):
        seen.append(req.extensions["timeout"])
        return httpx.Response(200, json={"user_id": 1, "updates": [], "marker": None})

    async with session(handler) as http:
        http.timeout = httpx.Timeout(1.5)
        client = MaxClient(http, secrets.token_hex(24))
        await client.me()
        await client.updates(None)
    assert seen[0]["read"] == 1.5
    assert seen[1]["read"] > 20
    assert seen[1]["connect"] == 1.5


async def test_backend_does_not_retry_claim_or_log_customer_data(caplog):
    sent = []
    key = secrets.token_hex(24)

    def handler(req):
        sent.append(req)
        raise httpx.ReadTimeout("личная информация")

    async with session(handler) as http:
        client = BackendClient(http, key)
        with pytest.raises(ApiError) as error:
            await client.request("POST", "/outbox/claim", {})
        assert error.value.status == 503
        assert len(sent) == 1
        assert not await client.ready()
        assert "личная информация" not in caplog.text
        assert key not in caplog.text


@pytest.mark.parametrize(
    ("path", "result"),
    [
        ("/catalog", {"products": None}),
        ("/customers/42/orders", {}),
        ("/outbox/claim", [1]),
        ("/events", "OK"),
        ("/cart/42", []),
    ],
)
async def test_bad_backend_response_shape(path, result):
    async with session(lambda req: httpx.Response(200, json=result)) as http:
        with pytest.raises(ApiError) as err:
            await BackendClient(http, secrets.token_hex(24)).request("GET", path)
        assert err.value.status == 502


async def test_only_backend_business_errors_include_detail():
    def handler(req):
        return httpx.Response(409, json={"detail": "Лимит исчерпан"})

    async with session(handler) as http:
        with pytest.raises(ApiError) as err:
            await BackendClient(http, secrets.token_hex(24)).request("POST", "/events", {})
        assert err.value.detail == "Лимит исчерпан"
        assert err.value.detail not in str(err.value)
        with pytest.raises(ApiError) as err:
            await MaxClient(http, secrets.token_hex(24)).me()
        assert err.value.detail == ""


async def test_max_json_validation_and_limits():
    async with session(lambda req: httpx.Response(200, json={})) as http:
        m = MaxClient(http, secrets.token_hex(24))
        for operation in (m.me(), m.subscriptions(), m.send(1, "a"), m.updates(0)):
            with pytest.raises(ApiError) as err:
                await operation
            assert err.value.status == 502
        for row in [[("t", "link")] * 8, [("x" * 129, "b")], [("x", "https://max.ru/example")] * 4]:
            with pytest.raises(ApiError) as err:
                await m.send(112, "Товар", [row])
            assert err.value.status == 400
        with pytest.raises(ApiError):
            await m.send(112, "Товар", [[("A", "b")]] * 31)
        with pytest.raises(ApiError):
            await m.send(0, "Товар")
    async with session(lambda req: httpx.Response(200, content=b"not-json")) as http:
        with pytest.raises(ApiError) as err:
            await MaxClient(http, secrets.token_hex(24)).me()
        assert err.value.status == 502
