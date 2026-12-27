import secrets
from unittest.mock import AsyncMock

import pytest
from test_runtime import update

from sausage_bot.clients import ApiError
from sausage_bot.config import Settings
from sausage_bot.dialog import Dialog
from sausage_bot.runtime import Runtime, normalize


async def test_personal_orders_only(monkeypatch):
    monkeypatch.setenv("MAX_ALLOWED_CHAT_ID", "")
    cfg = Settings(
        max_webhook_secret=secrets.token_hex(32),
        backend_bot_key=secrets.token_hex(32),
        callback_secret=secrets.token_hex(32),
    )
    assert cfg.max_allowed_chat_id is None
    api, mx = AsyncMock(), AsyncMock()
    d = Dialog(api, mx, cfg.callback_secret.get_secret_value(), "", None)
    r = Runtime(cfg, api, mx, d)
    await r.handle(update())
    assert normalize(update(group=None), None) is None
    api.request.assert_not_awaited()
    mx.send.assert_not_awaited()
    with pytest.raises(ApiError):
        await d.notify({"kind": "pool.opened", "target": -100, "payload": {}})
    u = update("Заказ: 1 ветчины")
    u["message"]["recipient"] = {"chat_type": "dialog"}
    await r.handle(u)
    assert api.request.await_args.args[2]["chatId"] == 99
    api.request.side_effect = ApiError(409)
    for cmd in ("/start", "/contacts"):
        u["message"]["body"] = {"mid": cmd, "text": cmd}
        await r.handle(u)
        assert "групп" not in mx.send.await_args.args[1].lower()
