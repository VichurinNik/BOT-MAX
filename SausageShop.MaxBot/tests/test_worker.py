import asyncio
from datetime import UTC, datetime, timedelta
from unittest.mock import AsyncMock

import httpx
import pytest
from test_runtime import settings, update

from sausage_bot.clients import ApiError, MaxClient
from sausage_bot.main import create
from sausage_bot.runtime import Runtime, normalize


def notice(n=1):
    return {
        "id": n,
        "target": 12,
        "until": (datetime.now(UTC) + timedelta(minutes=2)).isoformat(),
        "lease": "once",
        "attempts": 1,
    }


async def test_ack_loss_no_second_send():
    backend, dialog = AsyncMock(), AsyncMock()
    service = Runtime(settings(), backend, AsyncMock(), dialog)
    backend.request.side_effect = [ApiError(503), {}]
    with pytest.raises(ApiError):
        await service.deliver(notice())
    await service.deliver({**notice(), "lease": "reassigned"})
    dialog.notify.assert_awaited_once()
    assert backend.request.await_args.args[-1] == {"success": True, "lease": "reassigned"}


@pytest.mark.parametrize("status,stop", [(403, True), (404, True), (429, False), (503, False)])
async def test_notices(status, stop):
    backend, dialog = AsyncMock(), AsyncMock()
    backend.request.side_effect = [[notice(), notice(2)], {}, {}]
    dialog.notify.side_effect = [ApiError(status, retry_after=0.001), None]
    service = Runtime(settings(), backend, AsyncMock(), dialog)
    await service.batch()
    ack = backend.request.await_args_list[1].args[-1]
    assert not ack["success"] and ack["permanent"] == stop and service.errors == 1
    assert backend.request.await_args_list[2].args[-1]["success"]


async def test_marker(tmp_path):
    mx, d = AsyncMock(), AsyncMock()
    cfg = settings(state_dir=tmp_path)
    mx.updates.return_value = {"marker": 99, "updates": [update()]}
    d.handle.side_effect = [ApiError(503), None]
    service = Runtime(cfg, AsyncMock(), mx, d)
    with pytest.raises(ApiError):
        await service.poll()
    assert not (tmp_path / "marker").exists()
    await service.poll()
    mx.updates.return_value = {"marker": 100, "updates": []}
    await Runtime(cfg, AsyncMock(), mx, d).poll()
    mx.updates.assert_awaited_with(99)


async def test_concurrent_replays():
    dialog = AsyncMock()
    service = Runtime(settings(), AsyncMock(), AsyncMock(), dialog)
    await asyncio.gather(*(service.handle(update()) for _ in range(100)))
    dialog.handle.assert_awaited_once()
    assert service.repeats == 99


async def test_no_concurrent_transport(monkeypatch):
    cfg = settings(bot_mode="polling", max_bot_token="temporary")
    monkeypatch.setattr(MaxClient, "me", AsyncMock(return_value={}))
    monkeypatch.setattr(MaxClient, "subscriptions", AsyncMock(return_value={"subscriptions": [{}]}))
    app = create(cfg)
    with pytest.raises(RuntimeError, match="Webhook"):
        async with app.router.lifespan_context(app):
            pytest.fail()


@pytest.mark.parametrize(
    "mode,outbox,expected", [("mock", False, 200), ("polling", True, 503), ("webhook", False, 200)]
)
async def test_ready_distinguishes_disabled_jobs_from_live_ones(
    monkeypatch, mode, outbox, expected
):
    cfg = settings(
        bot_mode=mode, max_bot_token="" if mode == "mock" else "temporary", outbox_enabled=outbox
    )
    monkeypatch.setattr(MaxClient, "me", AsyncMock(return_value={}))
    monkeypatch.setattr(MaxClient, "subscriptions", AsyncMock(return_value={"subscriptions": []}))
    monkeypatch.setattr(Runtime, "worker", AsyncMock())
    app = create(cfg)
    async with (
        app.router.lifespan_context(app),
        httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as c,
    ):
        service = app.state.service
        service.backend.ready = AsyncMock(return_value=True)
        result = await c.get("/health/ready")
        assert result.status_code == expected
        assert result.json().get("mode") == mode
        assert result.json()["outboxEnabled"] is outbox
        assert result.json()["pollingEnabled"] is (mode == "polling")
        if mode == "polling":
            service.last_poll = service.last_claim = datetime.now(UTC).timestamp()
            assert (await c.get("/health/ready")).status_code == 200


async def test_webhook_limits():
    cfg = settings(outbox_enabled=False)
    app = create(cfg)
    async with (
        app.router.lifespan_context(app),
        httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as c,
    ):
        service = app.state.service
        service.backend.ready = AsyncMock(return_value=False)
        assert (await c.get("/health/ready")).status_code == 503
        service.dialog.handle = AsyncMock(side_effect=ApiError(503))
        headers = {"X-Max-Bot-Api-Secret": cfg.max_webhook_secret.get_secret_value()}
        assert (await c.post("/webhooks/max", headers=headers, json=update())).status_code == 503
        for _ in range(119):
            assert (
                await c.post("/webhooks/max", headers=headers, json=update("привет"))
            ).status_code == 200
        assert (await c.post("/webhooks/max", headers=headers, json=update())).status_code == 429


def test_start():
    e = normalize(
        {
            "update_type": "bot_started",
            "user": {"user_id": 9},
            "timestamp": 123456789,
            "payload": "catalog",
        },
        -100,
    )
    assert e["payload"] == "catalog" and e["chatId"] == 9
