from unittest.mock import AsyncMock

import pytest
from httpx import ASGITransport, AsyncClient
from test_runtime import settings, update

from sausage_bot.main import create


@pytest.mark.parametrize(
    "case,status",
    [
        ("missing", 403),
        ("wrong", 403),
        ("huge", 413),
        ("invalid", 400),
        ("wrongtype", 415),
        ("ok", 200),
    ],
)
async def test_hook(case, status):
    cfg = settings(outbox_enabled=False)
    app = create(cfg)
    async with (
        app.router.lifespan_context(app),
        AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as c,
    ):
        app.state.service.dialog.handle = AsyncMock()
        headers = {"content-type": "application/json"}
        if case != "missing":
            headers["X-Max-Bot-Api-Secret"] = (
                "wrong" if case == "wrong" else cfg.max_webhook_secret.get_secret_value()
            )
        if case == "wrongtype":
            headers["content-type"] = "text/plain"
        payload = {"huge": {"content": b"x" * 131073}, "invalid": {"content": b"["}}.get(
            case, {"json": update()}
        )
        assert (await c.post("/webhooks/max", headers=headers, **payload)).status_code == status
        assert app.state.service.dialog.handle.await_count == int(status == 200)
        assert (await c.get("/health")).status_code == 200
