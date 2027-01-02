"""Представление данных API. Цены строк и итогов приходят только с сервера."""

from datetime import datetime
from decimal import Decimal
from typing import Any
from zoneinfo import ZoneInfo

type Data = dict[str, Any]
type Buttons = list[list[tuple[str, str]]]
type View = tuple[str, Buttons, str | None]

def remaining_pieces(product: Data) -> int | None:
    remaining = product.get("remainingGrams")
    grams = product.get("estimatedUnitWeightGrams")
    if remaining is None or not grams:
        return None
    return max(0, int(Decimal(str(remaining)) // Decimal(str(grams))))


STATUS = {
    "Draft": "Ожидает подтверждения",
    "PendingReview": "На рассмотрении",
    "Rejected": "Отклонён",
    "Confirmed": "Заказ принят",
    "InProduction": "Изготавливается",
    "Ready": "Готов к получению",
    "Delivered": "Доставлен",
    "Cancelled": "Отменён",
}

MENU: Buttons = [
    [("Каталог", "catalog")],
    [("Корзина", "cart"), ("Мои заказы", "orders")],
    [("Текущий сбор", "pool")],
    [("Помощь", "help"), ("Контакты", "contacts")],
]
HOME = ("Меню", "menu")
CLOSED = (
    "Приём заказов временно закрыт. Проверить начало нового сбора можно в разделе «Текущий сбор»."
)
EXAMPLE = "Напишите «Заказ: 2 шт. название, 1 шт. название». Названия возьмите из каталога."


def money(amount: Any) -> str:
    value = Decimal(str(amount))
    fmt = ",.0f" if value == int(value) else ",.2f"
    return format(value, fmt).replace(",", " ").replace(".", ",") + " ₽"


def weight(grams: Any) -> str:
    n = Decimal(str(grams))
    value, unit = (n / 1000, "кг") if n >= 1000 else (n, "г")
    return f"{value.normalize():f} {unit}".replace(".", ",")


def date(value: str, tz: ZoneInfo) -> str:
    stamp = datetime.fromisoformat(value)
    months = [
        "января",
        "февраля",
        "марта",
        "апреля",
        "мая",
        "июня",
        "июля",
        "августа",
        "сентября",
        "октября",
        "ноября",
        "декабря",
    ]
    if stamp.tzinfo:
        stamp = stamp.astimezone(tz)
    suffix = f" в {stamp:%H:%M}" if "T" in value else ""
    return f"{stamp.day} {months[stamp.month - 1]} {stamp.year} г.{suffix}"


def timing(info: Data, tz: ZoneInfo) -> list[str]:
    parts = []
    if info.get("deadline"):
        parts.append("Приём до " + date(info["deadline"], tz))
    if info.get("deliveryDate"):
        parts.append("Выдача " + date(info["deliveryDate"], tz))
    if delivery := info.get("delivery"):
        parts.append(
            f"{delivery['city']} · доставка по умолчанию 0 ₽. Стоимость может уточнить продавец."
        )
    return parts


def rate(p: Data) -> str:
    if p.get("pricePerPiece") is not None:
        return money(p["pricePerPiece"]) + "/шт."
    return money(p["pricePerKg"]) + "/кг"


def piece_rate(p: Data) -> str:
    if p.get("estimatedUnitWeightGrams") and p.get("estimatedUnitPrice") is not None:
        return (
            "1 шт. ≈ "
            + weight(p["estimatedUnitWeightGrams"])
            + " · "
            + ("≈ " if p.get("pricePerKg") else "")
            + money(p["estimatedUnitPrice"])
        )
    return rate(p)


def pool_text(pool: Data, tz: ZoneInfo, announce: bool = False) -> str:
    parts = [f"Открыт сбор №{pool['poolId']} · {pool.get('name', '')}".rstrip(" ·")]
    if pool.get("description"):
        parts.append(pool["description"][:600])
    parts.extend(timing(pool, tz))
    if announce:
        parts.append("\nАссортимент")
        for p in pool["products"]:
            if sum(map(len, parts)) > 3200:
                parts.append("Весь список — в каталоге бота.")
                break
            parts.append(f"{p['name']} · {rate(p)}")
        first = next(
            (p for p in pool["products"] if p.get("canOrderPieces") and p.get("available", True)),
            None,
        )
        if first:
            parts.extend(["", "Пример заказа в группе", f"Заказ: 1 шт. {first['name']}"])
    return "\n".join(parts)


def product_text(p: Data) -> str:
    parts = [p["name"], rate(p)]
    if p.get("description"):
        parts.append(p["description"][:2000])
    if grams := p.get("estimatedUnitWeightGrams"):
        parts.append("Вес одной штуки ≈ " + weight(grams))
        if p.get("pricePerKg") and p.get("estimatedUnitPrice") is not None:
            parts.append("Цена за штуку ≈ " + money(p["estimatedUnitPrice"]))
    if p.get("limit") is not None:
        parts.append(f"Лимит сбора — {p['limit']} шт.")
    if p.get("remainingGrams") is not None and grams:
        parts.append(f"Осталось {remaining_pieces(p)} шт.")
    return "\n".join(parts)


def item_text(line: Data, actual: bool = False) -> str:
    parts = []
    if qty := line.get("quantity"):
        parts.append(f"{qty} шт.")
    if grams := line.get("weightGrams"):
        parts.append("+ " + weight(grams) if parts else weight(grams))
    if actual and line.get("actualWeightGrams") is not None:
        parts.append("факт " + weight(line["actualWeightGrams"]))
    elif line.get("quantity") and line.get("estimatedWeightGrams") is not None:
        parts.append("≈ " + weight(line["estimatedWeightGrams"]))
    if actual and line.get("finalPrice") is not None:
        parts.append(money(line["finalPrice"]))
    elif line.get("estimatedPrice") is not None:
        parts.append("≈ " + money(line["estimatedPrice"]))
    return str(line.get("name") or line.get("productName")) + "\n" + " · ".join(parts)


def totals(order: Data) -> str:
    items = order.get("items", [])
    parts = []
    if items:
        if all(i.get("actualWeightGrams") is not None for i in items):
            parts.append(
                "Фактический вес — "
                + weight(sum(Decimal(str(i["actualWeightGrams"])) for i in items))
            )
        elif all(i.get("estimatedWeightGrams") is not None for i in items):
            parts.append(
                "Плановый вес ≈ "
                + weight(sum(Decimal(str(i["estimatedWeightGrams"])) for i in items))
            )
    final = order.get("finalTotal") is not None
    if final:
        parts.append("Товары — " + money(order["finalTotal"]))
    elif order.get("estimatedTotal") is not None:
        parts.append("Товары ≈ " + money(order["estimatedTotal"]))
    if order.get("status") not in {"Cancelled", "Rejected"}:
        if order.get("deliveryFee") is None:
            parts.append("Доставка уточняется.")
        else:
            parts.append("Доставка — " + money(order["deliveryFee"]))
        if order.get("amountDue") is not None:
            parts.append(("К оплате — " if final else "К оплате ≈ ") + money(order["amountDue"]))
    return "\n".join(parts)


def receipt(title: str, order: Data, tz: ZoneInfo, preview: bool = False) -> str:
    parts = [title]
    if order.get("status") == "Rejected" and order.get("rejectionReason"):
        parts.append("Причина отказа — " + order["rejectionReason"])
    if order.get("createdAt"):
        parts.append("Дата заказа — " + date(order["createdAt"], tz))
    if order.get("poolId"):
        parts.append(f"Сбор №{order['poolId']}")
    parts.extend(timing(order, tz))
    parts.extend(item_text(i, not preview) for i in order.get("items", []))
    parts.append(totals(order))
    if preview:
        parts.append("Точная сумма за весовые товары будет известна после взвешивания.")
    if order.get("status") not in {"Cancelled", "Rejected", "Delivered"}:
        parts.append("Оплата при получении.")
    return "\n\n".join(parts)
