import json
import secrets
from unittest.mock import AsyncMock
from uuid import uuid4
from zoneinfo import ZoneInfo

import pytest

from sausage_bot.clients import ApiError
from sausage_bot.dialog import Dialog
from sausage_bot.views import date, money, weight

USER = 391
GROUP = -300
PRODUCT = {
    "productId": 11,
    "name": "Ветчина",
    "pricePerKg": 640,
    "estimatedUnitWeightGrams": 600,
    "estimatedUnitPrice": 384,
    "canOrderByWeight": True,
    "canOrderPieces": True,
    "category": "Колбасы",
    "imageUrl": "https://example.org/1.jpg",
    "available": True,
}
POOL = {
    "poolId": 19,
    "products": [PRODUCT],
    "deliveryDate": "2027-01-15",
    "deadline": "2027-01-12T21:30:00Z",
    "delivery": {"city": "Сызрань", "freeFromRub": 1000},
}
ITEM = {
    "productId": 11,
    "name": "Ветчина",
    "quantity": 2,
    "weightGrams": 0,
    "estimatedWeightGrams": 1200,
    "estimatedPrice": 768,
}
CART = {"poolId": 19, "version": 2, "items": [ITEM], "estimatedTotal": 768}


def test_values():
    assert money("1250.50") == "1 250,50 ₽"
    assert money(1250) == "1 250 ₽"
    assert weight(1500) == "1,5 кг"
    assert weight(250) == "250 г"
    assert date("2027-01-15", ZoneInfo("Europe/Moscow")) == "15 января 2027 г."
    assert "13 января" in date(POOL["deadline"], ZoneInfo("Europe/Moscow"))


def event(text="", chat=USER, uid=USER, payload=None):
    e = {
        "eventType": "message_created",
        "chatId": chat,
        "userId": uid,
        "timestamp": "2027-01-05T10:00:00Z",
        "messageId": "mid.1",
        "text": text,
    }
    if payload is not None:
        e.update(eventType="message_callback", callbackId="cb1", payload=payload)
    return e


def notice(kind, target, **data):
    return {"kind": kind, "target": target, "payload": json.dumps(data)}


def key(call, label):
    return next(value for row in call.args[2] for text, value in row if text == label)


@pytest.fixture
def app():
    api = AsyncMock()
    mx = AsyncMock()
    return (
        Dialog(
            api, mx, secrets.token_urlsafe(32), "Свяжитесь с владельцем", GROUP, username="shop_bot"
        ),
        api,
        mx,
    )


@pytest.mark.asyncio
async def test_group_only_prefixed_orders(app):
    dialog, api, mx = app
    for e in [event("привет", GROUP), event("/cart", GROUP), event("Заказ: 1 кг ветчины", -400)]:
        await dialog.handle(e)
    api.request.assert_not_awaited()
    e = event(" ЗаКАЗ: 2 штуки ветчины", GROUP)
    await dialog.handle(e)
    api.request.assert_awaited_once_with("POST", "/events", e)
    mx.send.assert_not_awaited()


@pytest.mark.asyncio
async def test_confirm_security(app, monkeypatch):
    dialog, api, mx = app
    action = str(uuid4())
    await dialog.notify(
        notice(
            "order.reply",
            GROUP,
            userId=USER,
            messageId="mid.1",
            response=dict(
                CART, orderId=5, status="Draft", confirmAction=action, cancelAction=str(uuid4())
            ),
        )
    )
    sent = mx.send.await_args
    assert "768 ₽" in sent.args[1] and "1,2 кг" in sent.args[1]
    payload = key(sent, "Подтвердить")
    for e in [
        event(chat=GROUP, uid=555, payload=payload),
        event(payload=payload),
        event(chat=GROUP, payload=payload + "x"),
        event(chat=GROUP, payload="плохо"),
    ]:
        await dialog.handle(e)
    api.request.assert_not_awaited()
    await dialog.handle(event(chat=GROUP, payload=payload))
    assert api.request.await_args.args[2]["actionId"] == action
    api.request.reset_mock()
    monkeypatch.setattr("sausage_bot.dialog.time", lambda: 10**10)
    await dialog.handle(event(chat=GROUP, payload=payload))
    api.request.assert_not_awaited()


@pytest.mark.asyncio
async def test_card_add_checkout(app):
    dialog, api, mx = app
    api.request.side_effect = lambda method, path, *args: POOL if path == "/catalog" else CART
    await dialog.handle(event("/catalog"))
    token = key(mx.send.await_args, "Ветчина")
    await dialog.handle(event(payload=token))
    card = mx.send.await_args
    assert "384 ₽" in card.args[1]
    assert card.kwargs["image_url"] == PRODUCT["imageUrl"]
    await dialog.handle(event(payload=key(card, "+")))
    card = mx.edit.await_args
    await dialog.handle(event(payload=key(card, "Добавить в покупки")))
    assert api.request.await_args.args[2]["quantity"] == 2
    assert api.request.await_args.args[2]["version"] == 2
    await dialog.handle(event(payload=key(mx.edit.await_args, "Оформить заказ")))
    assert api.request.await_args.args[2]["action"] == "checkout"


@pytest.mark.asyncio
async def test_announcements(app):
    dialog, _api, mx = app
    await dialog.notify(notice("pool.opened", GROUP, **POOL))
    assert "640 ₽" in mx.send.await_args.args[1]
    assert "https://max.ru/shop_bot?start=catalog" in str(mx.send.await_args.args)
    mx.pin.assert_not_awaited()
    await dialog.notify(notice("pool.Closed", GROUP, poolId=19))
    assert "закрыт" in mx.send.await_args.args[1]
    await dialog.notify(notice("pool.Cancelled", GROUP, poolId=19))
    assert "отменён" in mx.send.await_args.args[1]
    with pytest.raises(ApiError):
        await dialog.notify(notice("order.ready", GROUP, orderId=17, amountDue=2000))
    assert "2 000" not in str(mx.send.await_args)


@pytest.mark.asyncio
async def test_receipt_private(app):
    dialog, _api, mx = app
    await dialog.notify(
        notice(
            "order.ready",
            USER,
            orderId=17,
            amountDue=860,
            deliveryFee=60,
            finalTotal=800,
            items=[dict(ITEM, actualWeightGrams=1250, finalPrice=800)],
        )
    )
    assert mx.send.await_args.args[0] == USER
    assert "1,25 кг" in mx.send.await_args.args[1]
    assert "860 ₽" in mx.send.await_args.args[1]


@pytest.mark.asyncio
async def test_no_error_echo(app):
    dialog, api, mx = app
    api.request.side_effect = ApiError(422, "private")
    await dialog.handle(event("Заказ: дай мне", GROUP))
    assert "private" not in str(mx.send.await_args)
    assert "Заказ:" in mx.send.await_args.args[1]
    api.request.side_effect = ApiError(404)
    await dialog.handle(event("/start"))
    assert "закрыт" in mx.send.await_args.args[1]


@pytest.mark.parametrize(
    ("cmd", "piece"),
    [
        ("/start", "Добро пожаловать"),
        ("/menu", "Сбор"),
        ("/contacts", "Свяжитесь"),
        ("/help", "Оплата"),
        ("/pool", "15 января"),
        ("/cancel", "сохранены"),
        ("/unknown", "каталог"),
    ],
)
async def test_commands(app, cmd, piece):
    dialog, api, mx = app
    api.request.return_value = POOL
    await dialog.handle(event(cmd))
    assert piece.casefold() in mx.send.await_args.args[1].casefold()


async def test_pieces_via_keypad_and_edit_fallback(app):
    dialog, api, mx = app
    pool = POOL | {"products": [PRODUCT | {"canOrderPieces": True, "imageUrl": None}]}
    api.request.side_effect = lambda method, path, *args: pool if path == "/catalog" else CART
    await dialog.handle(event() | {"eventType": "bot_started", "payload": "catalog"})
    assert "1 шт. ≈ 600 г" in mx.send.await_args.args[1] and "384 ₽" in mx.send.await_args.args[1]
    mx.edit.side_effect = ApiError(404)
    for label in ["Ветчина", "Ввод", "4", "Добавить в покупки"]:
        await dialog.handle(event(payload=key(mx.send.await_args, label)))
    assert api.request.await_args.args[2]["weightGrams"] == 0
    assert api.request.await_args.args[2]["quantity"] == 4
    assert "В граммах" not in str(mx.send.await_args_list)
    assert "Вес одной штуки ≈ 600 г" in str(mx.send.await_args_list)


@pytest.mark.parametrize(
    ("label", "action"),
    [("1 +1шт", "set"), ("1 −1шт", "set"), ("Удалить №1", "remove"), ("Очистить корзину", "clear")],
)
async def test_change_cart(app, label, action):
    dialog, api, mx = app
    api.request.return_value = CART
    await dialog.handle(event("/cart"))
    await dialog.handle(event(payload=key(mx.send.await_args, label)))
    body = api.request.await_args.args[2]
    assert body["action"] == action
    assert body["version"] == 2
    assert body["eventId"] == "cb1"


@pytest.mark.parametrize("status", ["Confirmed", "PendingReview"])
async def test_order_navigation_and_change(app, status):
    dialog, api, mx = app
    cancel = str(uuid4())
    order = CART | {
        "status": status,
        "id": 43,
        "canEdit": True,
        "canCancel": True,
        "cancelAction": cancel,
    }
    api.request.side_effect = lambda method, path, *args: (
        [order] if path.endswith("/orders") else CART
    )
    await dialog.handle(event("/orders"))
    api.request.assert_awaited_with("GET", f"/customers/{USER}/orders")
    await dialog.handle(event(payload=key(mx.send.await_args, "Заказ №43")))
    detail = mx.edit.await_args
    await dialog.handle(event(payload=key(detail, "Изменить заказ")))
    assert api.request.await_args.args[2]["orderId"] == 43
    await dialog.handle(event(payload=key(detail, "Отменить заказ")))
    assert api.request.await_args.args[2]["actionId"] == cancel


async def test_paging_and_stale_pool(app):
    dialog, api, mx = app
    api.request.return_value = POOL | {
        "products": [PRODUCT | {"productId": n, "name": str(n)} for n in range(8)]
    }
    await dialog.handle(event("/catalog"))
    await dialog.handle(event(payload=key(mx.send.await_args, "Далее →")))
    token = key(mx.edit.await_args, "7")
    api.request.return_value = POOL | {"poolId": 20}
    await dialog.handle(event(payload=token))
    assert "другой сбор" in mx.edit.await_args.args[1]


async def test_pin_only_when_enabled(app):
    dialog, _, mx = app
    dialog.pin = True
    mx.send.return_value = {"message": {"body": {"mid": "mid.2"}}}
    await dialog.notify(notice("pool.opened", GROUP, **POOL))
    mx.pin.assert_awaited_once_with(GROUP, "mid.2")


@pytest.mark.parametrize("kind", ["order.production", "order.cancelled", "order.delivered"])
async def test_nonpublic_notice(app, kind):
    dialog, _, mx = app
    await dialog.notify(notice(kind, USER, orderId=5))
    assert mx.send.await_args.args[0] == USER
    assert "№5" in mx.send.await_args.args[1]
    with pytest.raises(ApiError):
        await dialog.notify(notice(kind, GROUP, orderId=5))


@pytest.mark.parametrize(
    "status,label", [("Confirmed", "принят"), ("PendingReview", "На рассмотрении")]
)
async def test_callback_status_edits_bot_message(app, status, label):
    dialog, _, mx = app
    await dialog.notify(
        notice(
            "order.reply",
            GROUP,
            userId=USER,
            messageId="mid.1",
            callbackId="cb",
            response={"status": status, "orderId": 8},
        )
    )
    mx.send.assert_not_awaited()
    assert mx.edit.await_args.args[0] == "mid.1"
    assert label in mx.edit.await_args.args[1]


async def test_changed_cart_prompt(app):
    dialog, api, mx = app
    api.request.side_effect = ApiError(409, "Корзина изменилась. Откройте её заново")
    await dialog.handle(event("/cart"))
    assert "/cart" in mx.send.await_args.args[1]


async def test_weight_only_display(app):
    dialog, api, mx = app
    api.request.return_value = POOL | {
        "products": [PRODUCT | {"imageUrl": None, "canOrderPieces": False, "remainingGrams": 150}]
    }
    api.request.side_effect = [api.request.return_value, api.request.return_value, CART]
    await dialog.handle(event("/catalog"))
    assert "недоступно" in mx.send.await_args.args[1]


async def test_no_stale_cart_paging(app):
    dialog, api, mx = app
    api.request.return_value = CART | {"items": [ITEM] * 7}
    await dialog.handle(event("/cart"))
    api.request.return_value = CART
    await dialog.handle(event(payload=key(mx.send.await_args, "Далее →")))
    assert "Ветчина" in mx.edit.await_args.args[1]


async def test_catalog_examples_use_server_product(app):
    dialog, _, mx = app
    await dialog.notify(notice("pool.opened", GROUP, **POOL))
    assert "Заказ: 1 шт. Ветчина" in mx.send.await_args.args[1]
    pool = POOL | {"products": [PRODUCT | {"canOrderPieces": False, "name": "Карбонат"}]}
    await dialog.notify(notice("pool.opened", GROUP, **pool))
    assert "Заказ:" not in mx.send.await_args.args[1]


async def test_callback_after_ack_failure(app):
    dialog, api, mx = app
    api.request.return_value = POOL
    await dialog.handle(event("/menu"))
    mx.answer.side_effect = ApiError(404)
    await dialog.handle(event(payload=key(mx.send.await_args, "Каталог")))
    assert "Ветчина" in mx.edit.await_args.args[1]


async def test_cart_change_handoff(app):
    dialog, api, mx = app
    api.request.return_value = CART
    await dialog.notify(
        notice(
            "order.reply",
            USER,
            userId=USER,
            fromCart=True,
            callbackId="cb",
            messageId="mid.1",
            response=CART
            | {
                "status": "Draft",
                "orderId": 8,
                "confirmAction": str(uuid4()),
                "cancelAction": str(uuid4()),
            },
        )
    )
    await dialog.handle(event(payload=key(mx.edit.await_args, "Изменить")))
    api.request.assert_awaited_once_with("GET", f"/cart/{USER}")
    assert "Корзина" in mx.edit.await_args.args[1]


@pytest.mark.parametrize(
    "status,label", [("Confirmed", "принят"), ("PendingReview", "На рассмотрении")]
)
async def test_act_feedback(app, status, label):
    dialog, api, mx = app
    api.request.return_value = {"orderId": 5, "status": status}
    await dialog.notify(
        notice(
            "order.reply",
            GROUP,
            userId=USER,
            messageId="mid.1",
            response=CART
            | {
                "orderId": 5,
                "status": "Draft",
                "confirmAction": str(uuid4()),
                "cancelAction": str(uuid4()),
            },
        )
    )
    await dialog.handle(event(chat=GROUP, payload=key(mx.send.await_args, "Подтвердить")))
    assert label in mx.answer.await_args.args[1]


async def test_big_receipt(app):
    dialog, _, mx = app
    lines = [ITEM | {"name": str(n) + "Ветчина" * 20} for n in range(150)]
    await dialog.notify(
        notice(
            "order.ready",
            USER,
            orderId=5,
            amountDue=2000,
            deliveryFee=0,
            finalTotal=2000,
            items=lines,
        )
    )
    assert all(len(call.args[1]) <= 4000 for call in mx.send.await_args_list)
    assert "2 000 ₽" in mx.send.await_args.args[1]


async def test_photo_rejected_fallback(app):
    dialog, api, mx = app
    api.request.side_effect = [POOL, POOL, CART]
    await dialog.handle(event("/catalog"))
    mx.send.side_effect = [ApiError(400), {}]
    await dialog.handle(event(payload=key(mx.send.await_args, "Ветчина")))
    assert mx.send.await_args.kwargs.get("image_url") is None
    assert "384 ₽" in mx.send.await_args.args[1]


async def test_backend_outage_rate_limit(app):
    dialog, api, mx = app
    api.request.side_effect = ApiError(503)
    for _ in range(2):
        with pytest.raises(ApiError):
            await dialog.handle(event("/cart"))
    mx.send.assert_awaited_once()
    assert "недоступен" in mx.send.await_args.args[1]


@pytest.mark.parametrize("status", ["Confirmed", "PendingReview"])
async def test_delivery_on_existing_order(app, status):
    dialog, api, mx = app
    api.request.return_value = [
        dict(CART, id=5, status=status, canSetDelivery=True, hasDelivery=False)
    ]
    await dialog.handle(event("/orders"))
    await dialog.handle(event(payload=key(mx.send.call_args, "Заказ №5")))
    action = key(mx.edit.call_args, "Указать доставку")
    api.request.return_value = {"step": "first", "orderId": 5, "token": str(uuid4())}
    await dialog.handle(event(payload=action))
    assert api.request.call_args.args[2]["orderId"] == 5
    assert "Введите имя" in mx.edit.call_args.args[1]
    await dialog.handle(event("Пётр"))
    assert api.request.call_args.args[2]["value"] == "Пётр"


@pytest.mark.asyncio
@pytest.mark.parametrize(
    "step,change", [("phoneCheck", "phone"), ("addressCheck", "address"), ("nameCheck", "name")]
)
async def test_repeat_contact_private(app, step, change):
    dialog, api, mx = app
    token = str(uuid4())
    api.request.return_value = {
        "step": step,
        "orderId": 3,
        "token": token,
        "phone": "+79000000001",
        "address": "Тестовая 1",
        "first": "Пётр",
        "last": "Тестов",
    }
    await dialog.handle(event("/delivery"))
    choice = key(mx.send.call_args, "Изменить")
    assert dialog._decode(USER, USER, choice) == f"contact:{change}:{token}"
    assert not dialog._decode(USER + 1, USER + 1, choice)
    assert not dialog._decode(USER, GROUP, choice)
    assert "Тестовая" not in choice and "900000" not in choice
    await dialog.handle(event(payload=key(mx.send.call_args, "Да")))
    assert api.request.call_args.args[2]["action"] == "yes"


@pytest.mark.asyncio
async def test_group_does_not_read_contact(app):
    dialog, api, mx = app
    api.request.return_value = {"contactRequired": True}
    action = dialog._buttons(USER, GROUP, [[("ok", "act:" + str(uuid4()))]])[0][0][1]
    await dialog.handle(event(chat=GROUP, payload=action))
    assert api.request.await_count == 1
    assert "/delivery" in mx.answer.call_args.args[1]
    mx.edit.assert_not_awaited()
    mx.send.assert_not_awaited()


async def test_rejected_order_history(app):
    dialog, api, mx = app
    api.request.return_value = [
        dict(CART, id=43, status="Rejected", rejectionReason="Нет мест", amountDue=768)
    ]
    await dialog.handle(event("/orders"))
    assert "Отклонён" in mx.send.await_args.args[1]
    await dialog.handle(event(payload=key(mx.send.await_args, "Заказ №43")))
    text = mx.edit.await_args.args[1]
    assert "Нет мест" in text and "Отклонён" in text
    assert "К оплате" not in text and "Оплата" not in text and "Доставка уточняется" not in text


@pytest.mark.parametrize(
    "kind,label", [("order.approved", "принят"), ("order.rejected", "Нет мест")]
)
async def test_review_notice_is_private(app, kind, label):
    dialog, _, mx = app
    data = {"orderId": 5, "reason": "Нет мест" if kind == "order.rejected" else None}
    await dialog.notify(notice(kind, USER, **data))
    assert mx.send.await_args.args[0] == USER
    assert label in mx.send.await_args.args[1] and "№5" in mx.send.await_args.args[1]
    with pytest.raises(ApiError):
        await dialog.notify(notice(kind, GROUP, **data))
    mx.send.assert_awaited_once()


@pytest.mark.parametrize(
    "confirming,label", [(True, "Подтвердить заказ"), (False, "Сохранить доставку")]
)
async def test_contact_review_explains_owner_decision(app, confirming, label):
    dialog, api, mx = app
    api.request.return_value = {
        "step": "review",
        "orderId": 5,
        "token": str(uuid4()),
        "confirming": confirming,
        "first": "Иван",
        "last": "Тестов",
        "phone": "+79000000000",
        "address": "Тестовая 1",
    }
    await dialog.handle(event("/delivery"))
    assert "на рассмотрение" in mx.send.call_args.args[1]
    assert key(mx.send.call_args, label)
