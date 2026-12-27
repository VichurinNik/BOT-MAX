import secrets
import time
from unittest.mock import AsyncMock

import pytest

from sausage_bot.config import Settings
from sausage_bot.runtime import Runtime, normalize


def settings(**kw):
    return Settings(
        max_allowed_chat_id=-100,
        max_webhook_secret=secrets.token_hex(32),
        backend_bot_key=secrets.token_hex(32),
        callback_secret=secrets.token_hex(32),
        **kw,
    )


def update(text="Заказ: 1 тест", group=-100):
    return {
        "update_type": "message_created",
        "timestamp": int(time.time() * 1000),
        "message": {
            "sender": {"user_id": 99},
            "recipient": {"chat_type": "chat", "chat_id": group},
            "body": {"mid": "mid.1", "text": text},
        },
    }


def test_ignore():
    assert not normalize(update("привет"), -100)
    assert not normalize(update(group=-44), -100)
    u = update()
    u["message"]["sender"]["is_bot"] = True
    assert not normalize(u, -100)
    assert normalize(update(), -100)["chatId"] == -100


def test_secret():
    with pytest.raises(ValueError):
        settings(bot_mode="webhook")
    with pytest.raises(ValueError):
        settings(max_bot_token=secrets.token_hex(32))


async def test_duplicate():
    dialog = AsyncMock()
    service = Runtime(settings(), AsyncMock(), AsyncMock(), dialog)
    await service.handle(update())
    await service.handle(update())
    dialog.handle.assert_awaited_once()


async def test_lease():
    backend, dialog = AsyncMock(), AsyncMock()
    service = Runtime(settings(), backend, AsyncMock(), dialog)
    await service.deliver({"id": 1, "lease": "a", "until": "2000-01-01T00:00:00Z"})
    dialog.notify.assert_not_called()
    backend.request.assert_not_called()


def test_safe_defaults():
    assert not settings().outbox_enabled
    with pytest.raises(ValueError):
        settings(bot_mode="webhook", max_bot_token="bad\nvalue")


def test_empty_callback():
    u = update()
    u.update(update_type="message_callback", callback=None)
    with pytest.raises(ValueError):
        normalize(u, -100)
