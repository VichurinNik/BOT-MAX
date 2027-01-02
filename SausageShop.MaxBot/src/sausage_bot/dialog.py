"""Customer interaction. Business state, authorization and prices stay in the C# API."""

import hmac
import json
import logging
from base64 import urlsafe_b64encode
from collections import OrderedDict
from time import time
from typing import Any
from zoneinfo import ZoneInfo

from . import views as v
from .clients import ApiError
from .contact import contact_view
from .views import Buttons, Data, View

PAGE = 6
STALE = "Кнопка устарела или предназначена другому покупателю. Откройте /menu."
HELP = (
    "Выберите товар в каталоге, укажите количество и нажмите «Добавить в покупки». "
    "Нажмите «Оформить заказ» и проверьте его перед подтверждением. "
    "Укажите получателя, телефон и адрес в личном чате. Продолжить ввод можно через /delivery. "
    "Организатор рассмотрит заявку. Решение придёт в личный чат. Оплата при получении.\n\n"
    + v.EXAMPLE
    + "\n\nИзменение и отмена — в разделе «Мои заказы» до окончания приёма заказов."
)
BACK = [("Продолжить покупки", "catalog"), v.HOME]


def pager(prefix: str, page: int, count: int) -> Buttons:
    row = []
    if page:
        row.append(("← Назад", f"{prefix}:{page - 1}"))
    if (page + 1) * PAGE < count:
        row.append(("Далее →", f"{prefix}:{page + 1}"))
    return [row] if row else []


def pages(text: str) -> list[str]:
    parts = []
    while len(text) > 3800:
        cut = text.rfind("\n", 0, 3800)
        if cut <= 0:
            cut = 3800
        parts.append(text[:cut])
        text = text[cut:].lstrip("\n")
    return [*parts, text]


def problem(error: ApiError) -> str:
    if error.status == 403:
        return "Это действие доступно только автору заказа."
    if error.status == 404:
        return v.CLOSED
    if "поштучно" in error.detail.lower():
        return "Принимаем заказы только поштучно. Например, «Заказ: 2 шт. Ветчина»."
    if "лимит" in error.detail.lower():
        return "Лимит товара исчерпан. Уменьшите количество или выберите другой товар."
    if "корзина изменилась" in error.detail.lower():
        return "Корзина изменилась. Откройте /cart и проверьте состав."
    if "корзин" in error.detail.lower():
        return "Проверьте содержимое корзины. Для изменения заказа нужна пустая корзина."
    if error.status == 409:
        return "Сбор закрыт или заказ изменился. Проверьте /orders и /cart."
    return "Проверьте название, количество и единицы измерения. " + v.EXAMPLE


class Dialog:
    def __init__(
        self,
        backend: Any,
        max_client: Any,
        secret: str,
        contacts: str,
        group_id: int | None,
        username: str = "",
        pin: bool = False,
        timezone: str = "Europe/Moscow",
    ):
        self.api = backend
        self.mx = max_client
        if not secret:
            raise ValueError("Missing callback key")
        self.key = secret.encode()
        self.group = group_id
        self.contacts = contacts
        self.username = username.lstrip("@")
        self.pin = pin
        self.tz = ZoneInfo(timezone)
        self.outage_until: OrderedDict[int, float] = OrderedDict()

    def _sign(self, uid: int, chat: int, body: str) -> str:
        data = f"dialog-v1:{uid}:{chat}:{body}".encode()
        return urlsafe_b64encode(hmac.digest(self.key, data, "sha256")[:16]).decode().rstrip("=")

    def _buttons(self, uid: int, chat: int, rows: Buttons) -> Buttons:
        def encode(action: str) -> str:
            body = f"{action}.{int(time()) + 86400}"
            return body + "." + self._sign(uid, chat, body)

        return [[(label, encode(action)) for label, action in row] for row in rows]

    def _decode(self, uid: int, chat: int, payload: str) -> str:
        if not isinstance(payload, str) or not payload.isascii() or len(payload) > 256:
            return ""
        body, _, signature = payload.rpartition(".")
        action, _, expires = body.rpartition(".")
        if (
            not hmac.compare_digest(self._sign(uid, chat, body), signature)
            or not expires.isdigit()
            or int(expires) <= time()
        ):
            return ""
        return action

    async def _show(
        self,
        chat: int,
        text: str,
        buttons: Buttons,
        mid: str | None = None,
        image: str | None = None,
        reply: str | None = None,
    ) -> Any:
        chunks = pages(text)
        for part in chunks[:-1]:
            await self.mx.send(chat, part)
        if mid and not image and len(chunks) == 1:
            try:
                return await self.mx.edit(mid, text, buttons or None)
            except ApiError as ex:
                if ex.status not in (400, 403, 404, 405):
                    raise
        try:
            return await self.mx.send(
                chat, chunks[-1], buttons or None, image_url=image, reply_to=reply
            )
        except ApiError as ex:
            if not (image or reply) or ex.status not in (400, 404, 422):
                raise
            return await self.mx.send(chat, chunks[-1], buttons or None)

    async def _answer(self, e: Data, text: str) -> None:
        try:
            await self.mx.answer(e["callbackId"], text)
        except ApiError:
            # Callback acknowledgements are transient, never replay the order for them.
            logging.getLogger(__name__).warning("callback_ack_failed")

    async def _outage(self, event: Data) -> None:
        # Keep the original error retryable. Avoid repeated warnings on webhook redelivery.
        chat = event["chatId"]
        now = time()
        if self.outage_until.get(chat, 0) > now:
            return
        self.outage_until[chat] = now + 60
        self.outage_until.move_to_end(chat)
        if len(self.outage_until) > 1024:
            self.outage_until.popitem(last=False)
        text = "Сервис временно недоступен. Перед повторным оформлением проверьте /orders в личном диалоге."
        if event.get("callbackId"):
            await self._answer(event, text)
        else:
            try:
                await self.mx.send(chat, text)
            except ApiError:
                logging.getLogger(__name__).warning("outage_warning_failed")

    async def handle(self, event: Data) -> None:
        uid, chat = event["userId"], event["chatId"]
        if uid <= 0 or chat not in (uid, self.group):
            return
        cb = event["eventType"] == "message_callback"
        text = (event.get("text") or "").strip()
        if cb:
            command = self._decode(uid, chat, event.get("payload", ""))
            if not command or (chat != uid and not command.startswith("act:")):
                await self._answer(event, STALE)
                return
        elif event["eventType"] == "message_created" and text.casefold().startswith("заказ:"):
            command = "text"
        elif chat != uid:
            return
        elif event["eventType"] == "bot_started":
            command = "catalog" if event.get("payload") == "catalog" else "start"
        else:
            command = text[1:].casefold() if text.startswith("/") else "help"
            if command not in {
                "start",
                "menu",
                "catalog",
                "cart",
                "orders",
                "order",
                "pool",
                "help",
                "contacts",
                "cancel",
                "delivery",
            }:
                command = "help"
            if text and not text.startswith("/"):
                command = "input"
        feedback = "Готово"
        try:
            if command == "text" or command.startswith("act:"):
                outgoing = event.copy()
                if cb:
                    outgoing.pop("payload", None)
                    outgoing["actionId"] = command.split(":")[1]
                result = await self.api.request("POST", "/events", outgoing)
                if cb and isinstance(result, dict):
                    if result.get("editCancelled"):
                        feedback = "Изменения отменены"
                    elif result.get("status") in {"PendingReview", "Confirmed"}:
                        feedback = v.STATUS[result["status"]]
                    elif result.get("status") == "Cancelled":
                        feedback = "Заказ отменён"
                view = None
                if cb and isinstance(result, dict) and result.get("contactRequired") is True:
                    if chat == uid:
                        view = await self._private(event, "delivery")
                        feedback = "Данные доставки"
                    else:
                        feedback = "Продолжите в личном чате бота — /delivery"
            else:
                view = await self._private(event, command)
        except ApiError as ex:
            if ex.status not in (400, 403, 404, 409, 422):
                await self._outage(event)
                raise
            msg = problem(ex)
            if cb:
                await self._answer(event, msg)
                return
            view = (msg, v.MENU if uid == chat else [], None)
        if cb:
            await self._answer(event, feedback)
        if view:
            body, rows, image = view
            await self._show(
                chat,
                body,
                self._buttons(uid, chat, rows),
                event.get("messageId") if cb else None,
                image,
                event.get("messageId") if chat != uid else None,
            )

    async def _private(self, e: Data, command: str) -> View | None:
        uid = e["userId"]
        cmd, *args = command.split(":")
        if cmd == "help":
            return HELP, v.MENU, None
        if cmd == "rewrite":
            return (
                "Отмените черновик и отправьте исправленный текст. Можно также собрать заказ через каталог.",
                [[("Отменить черновик", "act:" + args[0])], BACK],
                None,
            )
        if cmd == "contacts":
            return (
                self.contacts
                or "Контакты организатора пока не указаны. Проверить заказ можно в разделе «Мои заказы».",
                [[v.HOME]],
                None,
            )
        if cmd in {"cancel", "delivery", "input", "contact"}:
            request: Data = {
                "userId": uid,
                "chatId": e["chatId"],
                "eventId": e.get("callbackId") or e.get("messageId") or "state",
                "timestamp": e.get("timestamp"),
            }
            if cmd == "delivery":
                request.update(action="start" if args else "state")
                if args:
                    request.update(orderId=int(args[0]))
            elif cmd == "contact":
                request.update(action=args[0], token=args[1])
            elif cmd == "input":
                request.update(action="input", value=e["text"])
            else:
                request.update(action="stop")
            form = await self.api.request("POST", "/contact", request)
            if cmd == "input" and form.get("step") == "none":
                return HELP, v.MENU, None
            if cmd != "cancel" and request["action"] != "abort":
                return contact_view(form)
            return "Действие отменено. Корзина и заказы сохранены.", v.MENU, None
        if cmd in {"orders", "detail"}:
            orders = await self.api.request("GET", f"/customers/{uid}/orders")
            return self._orders(orders, cmd, int(args[0]) if args else 0)
        if cmd in {"start", "menu", "pool", "catalog", "item", "num"}:
            try:
                pool = await self.api.request("GET", "/catalog")
            except ApiError as ex:
                if ex.status in (404, 409):
                    return v.CLOSED, v.MENU, None
                raise
            if cmd in {"start", "menu", "pool"}:
                title = (
                    "Добро пожаловать! Здесь можно заказать домашнюю продукцию.\n\n"
                    if cmd == "start"
                    else ""
                )
                return title + v.pool_text(pool, self.tz), v.MENU, None
            if args and int(args[0]) != pool["poolId"]:
                return "Уже начался другой сбор.", [BACK], None
            if cmd == "catalog":
                return self._catalog(pool, int(args[1]) if args else 0)
            if len(args) == 3:
                cart = await self.api.request("GET", f"/cart/{uid}")
                if cart["poolId"] != pool["poolId"]:
                    return v.CLOSED, v.MENU, None
                args.append(str(cart["version"]))
            return self._product(pool, args, cmd == "num")
        if cmd in {"cart", "order", "edit"}:
            cart = await self.api.request("GET", f"/cart/{uid}")
            if cmd == "cart" or (cmd == "order" and not cart["items"]):
                return self._cart(cart, int(args[0]) if args else 0)
            if cmd == "edit" and cart["poolId"] != int(args[0]):
                return v.CLOSED, v.MENU, None
            args = [str(cart["poolId"]), str(cart["version"]), *args[1:]]
            if cmd == "order":
                cmd = "checkout"
        if cmd not in {"add", "set", "remove", "checkout", "clear", "edit"}:
            return STALE, v.MENU, None
        body: Data = {
            "userId": uid,
            "poolId": int(args[0]),
            "version": int(args[1]),
            "eventId": e.get("callbackId") or e["messageId"],
            "action": cmd,
        }
        if cmd == "edit":
            body.update(orderId=int(args[2]))
        if cmd in {"add", "set", "remove"}:
            body.update(productId=int(args[2]))
        if cmd in {"add", "set"}:
            body.update(quantity=int(args[3]), weightGrams=int(args[4]))
        if cmd == "checkout":
            body.update(callbackId=e.get("callbackId"), messageId=e.get("messageId"))
        updated = await self.api.request("POST", "/cart", body)
        return None if cmd == "checkout" else self._cart(updated, 0)

    def _catalog(self, pool: Data, page: int) -> View:
        pid = pool["poolId"]
        products = sorted(pool["products"], key=lambda p: p.get("category") or "")
        lines = ["Каталог · выберите товар"]
        rows: Buttons = []
        last = ""
        for p in products[page * PAGE : (page + 1) * PAGE]:
            category = p.get("category") or "Продукция"
            if category != last:
                lines.append("\n" + category)
                last = category
            active = p.get("available", True) and p.get("canOrderPieces")
            lines.append(p["name"] + " · " + (v.piece_rate(p) if active else "недоступно"))
            if active:
                rows.append([(p["name"][:20], f"item:{pid}:{page}:{p['productId']}")])
        rows.extend(pager(f"catalog:{pid}", page, len(products)))
        rows.append([("Корзина", "cart"), v.HOME])
        return "\n".join(lines), rows, None

    def _product(self, pool: Data, args: list[str], keypad: bool) -> View:
        pid, page, product, version = map(int, args[:4])
        p = next((x for x in pool["products"] if x["productId"] == product), None)
        if not p or not p.get("available", True):
            return "Товар больше недоступен.", [BACK], None
        if not p.get("canOrderPieces") or (len(args) > 4 and args[4] != "q"):
            return "Заказы только поштучно. Выберите доступный товар.", [BACK], None
        remaining = v.remaining_pieces(p)
        maximum = min(remaining, 100000) if remaining is not None else 100000
        if maximum == 0:
            return "Товар больше недоступен.", [BACK], None
        qty = min(maximum, int(args[5]) if len(args) > 5 else 1)
        base = f"{pid}:{page}:{product}:{version}:q"
        text = v.product_text(p) + f"\n\nВыбрано — {qty} шт."
        rows: Buttons = []
        if keypad:
            text += "\nУкажите число штук."

            def digit(n: int) -> tuple[str, str]:
                new = qty * 10 + n
                if new > maximum:
                    new = qty
                return str(n), f"num:{base}:{new}"

            rows.extend([[digit(n + j) for j in range(3)] for n in (1, 4, 7)])
            rows.append(
                [
                    ("Сброс", f"num:{base}:0"),
                    digit(0),
                    ("⌫", f"num:{base}:{qty // 10}"),
                ]
            )
        else:
            controls = [("−", f"item:{base}:{max(1, qty - 1)}"), ("Ввод", f"num:{base}:0")]
            if qty < maximum:
                controls.append(("+", f"item:{base}:{qty + 1}"))
            rows.append(controls)
        if qty:
            rows.append([("Добавить в покупки", f"add:{pid}:{version}:{product}:{qty}:0")])
        rows.append([("Назад", f"catalog:{pid}:{page}"), v.HOME])
        return text, rows, p.get("imageUrl") if len(args) == 4 else None

    def _cart(self, cart: Data, page: int) -> View:
        if not cart["items"]:
            return "Корзина пуста.", [BACK], None
        page = min(page, (len(cart["items"]) - 1) // PAGE)
        lines = ["Корзина"]
        if oid := cart.get("editingOrderId"):
            lines.append(
                f"После подтверждения изменений заказ №{oid} снова поступит на рассмотрение."
            )
        base = f"{cart['poolId']}:{cart['version']}"
        rows: Buttons = []
        for n, i in enumerate(
            cart["items"][page * PAGE : (page + 1) * PAGE], start=page * PAGE + 1
        ):
            lines.append(f"{n}. " + v.item_text(i))
            key = f"{base}:{i['productId']}"
            qty, grams = i.get("quantity") or 0, i.get("weightGrams") or 0
            remove = f"remove:{key}"
            if qty and not grams:
                rows.append(
                    [
                        (f"{n} −1шт", f"set:{key}:{qty - 1}:0" if qty > 1 else remove),
                        (f"{n} +1шт", f"set:{key}:{qty + 1}:0"),
                    ]
                )
            rows.append([(f"Удалить №{n}", remove)])
        lines.append(v.totals(cart))
        rows.extend(pager("cart", page, len(cart["items"])))
        rows.extend(
            [
                [("Оформить заказ", f"checkout:{base}")],
                [("Очистить корзину", f"clear:{base}")],
                BACK,
            ]
        )
        return "\n\n".join(lines), rows, None

    def _orders(self, orders: list[Data], cmd: str, n: int) -> View:
        rows: Buttons = []
        if cmd == "orders":
            lines = ["Мои заказы" if orders else "У вас пока нет заказов."]
            for order in orders[n * PAGE : (n + 1) * PAGE]:
                oid = order["id"]
                title = f"№{oid} · {v.STATUS[order['status']]}"
                if order.get("createdAt"):
                    title += " · " + v.date(order["createdAt"], self.tz)
                lines.append(title + "\n" + v.totals(order))
                rows.append([(f"Заказ №{oid}", f"detail:{oid}")])
            rows.extend(pager("orders", n, len(orders)))
            rows.append([v.HOME])
            return "\n\n".join(lines), rows, None
        current = next((o for o in orders if o["id"] == n), None)
        if not current:
            return "Заказ недоступен.", v.MENU, None
        if current.get("confirmAction") and current["status"] == "Draft":
            rows.append([("Подтвердить", "act:" + current["confirmAction"])])
        if current.get("canSetDelivery"):
            rows.append(
                [
                    (
                        "Изменить доставку" if current.get("hasDelivery") else "Указать доставку",
                        f"delivery:{n}",
                    )
                ]
            )
        if current.get("canEdit"):
            rows.append([("Изменить заказ", f"edit:{current['poolId']}:{n}")])
        if current.get("canCancel"):
            rows.append([("Отменить заказ", "act:" + current["cancelAction"])])
        rows.append([("Мои заказы", "orders"), v.HOME])
        return (
            v.receipt(f"Заказ №{n} · {v.STATUS[current['status']]}", current, self.tz),
            rows,
            None,
        )

    async def notify(self, notice: Data) -> None:
        target = notice["target"]
        kind = notice["kind"].lower()
        data = notice["payload"]
        if isinstance(data, str):
            data = json.loads(data)
        rows: Buttons = []
        if kind.startswith("pool."):
            if self.group is None or target != self.group:
                raise ApiError(403)
            if kind == "pool.opened":
                text = v.pool_text(data, self.tz, True)
                if self.username:
                    rows = [[("Оформить заказ", f"https://max.ru/{self.username}?start=catalog")]]
                sent = await self._show(target, text, rows)
                if self.pin:
                    try:
                        await self.mx.pin(target, sent["message"]["body"]["mid"])
                    except (ApiError, KeyError, TypeError):
                        logging.getLogger(__name__).warning("announcement_pin_failed")
                return
            if kind == "pool.closed":
                text = f"Сбор №{data['poolId']} закрыт. Спасибо за заказы! О готовности сообщим отдельно."
            elif kind == "pool.cancelled":
                text = f"Сбор №{data['poolId']} отменён. Извините за неудобства."
            else:
                raise ApiError(422)
            await self._show(target, text, rows)
            return
        if kind == "order.reply":
            user = data["userId"]
            if user <= 0 or target not in {user, self.group}:
                raise ApiError(403)
            order = data["response"]
            draft = order["status"] == "Draft" or bool(order.get("confirmAction"))
            if draft:
                title = f"Проверьте заказ №{order['orderId']}"
                if order.get("editingOrderId"):
                    title = "Проверьте изменения заказа"
                text = v.receipt(title, order, self.tz, True)
                rows = [
                    [("Подтвердить", "act:" + order["confirmAction"])],
                    [("Отменить", "act:" + order["cancelAction"])],
                ]
                if user == target:
                    rows.append(
                        [
                            (
                                "Изменить",
                                "cart"
                                if data.get("fromCart")
                                else "rewrite:" + order["cancelAction"],
                            )
                        ]
                    )
            elif order.get("editCancelled"):
                text = "Изменения отменены. Исходный заказ сохранён."
            elif order["status"] == "PendingReview":
                text = (
                    f"Заказ №{order['orderId']} · На рассмотрении"
                )
            elif order["status"] == "Confirmed":
                text = f"Заказ №{order['orderId']} принят. Сообщим о готовности."
            elif order["status"] == "Cancelled":
                text = f"Заказ №{order['orderId']} отменён."
            else:
                raise ApiError(422)
            mid = data.get("messageId")
            await self._show(
                target,
                text,
                self._buttons(user, target, rows),
                mid if data.get("callbackId") else None,
                reply=mid if target != user and draft else None,
            )
            return
        if target <= 0 or target == self.group:
            raise ApiError(403)
        if kind == "order.ready":
            text = v.receipt(f"Ваш заказ №{data['orderId']} готов!", data, self.tz)
        elif kind == "order.approved":
            text = f"Заказ №{data['orderId']} принят. Сообщим о готовности."
        elif kind == "order.rejected":
            text = f"Заказ №{data['orderId']} отклонён. Причина отказа — {data['reason']}"
        elif kind in {"order.production", "order.cancelled", "order.delivered"}:
            status = {
                "order.production": "изготавливается",
                "order.cancelled": "отменён",
                "order.delivered": "доставлен",
            }[kind]
            text = f"Заказ №{data['orderId']} {status}."
        else:
            raise ApiError(422)
        await self._show(target, text, self._buttons(target, target, [[("Мои заказы", "orders")]]))
