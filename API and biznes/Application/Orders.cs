namespace Shop;

public sealed partial class ShopService
{
    static void Accepting(Pool p) =>
        Check(
            p.Status == Stage.Open && !(p.Deadline <= DateTimeOffset.UtcNow),
            "Приём заказов закрыт",
            409
        );

    Task Capacity(Pool p, Order order, CancellationToken ct) => Capacity(p, order.Items, ct);

    async Task Capacity(Pool p, IEnumerable<Line> lines, CancellationToken ct, Order? replacing = null)
    {
        var used = (await Plan(p.Id, ct)).ToDictionary(
            x => x.ProductId,
            x => x.EstimatedWeightGrams
        );
        foreach (var line in lines)
        {
            var offer = p.Products.Single(x => x.Id == line.OfferId);
            var reserved = replacing?.Status == Status.Confirmed
                ? replacing.Items.FirstOrDefault(x => x.OfferId == line.OfferId)?.EstimatedWeightGrams ?? 0
                : 0;
            Check(
                !(
                    used.GetValueOrDefault(offer.ProductId) - reserved + line.EstimatedWeightGrams
                    > offer.Limit * offer.EstimatedUnitWeightGrams
                ),
                "Превышен лимит: " + offer.Name,
                409
            );
        }
    }

    static void SubmitForReview(Order o)
    {
        o.Status = Status.PendingReview;
        o.ConfirmedAt = null;
        o.ConfirmAction = Guid.NewGuid();
        o.CancelAction = Guid.NewGuid();
    }

    public async Task<OrderView> Review(long id, ReviewInput input, CancellationToken ct)
    {
        var o = await Read<Order>(id, ct);
        Check(
            o.Status == Status.PendingReview && o.UpdatedAt == input.UpdatedAt,
            "Заявка изменилась. Обновите заказ",
            409
        );
        var pool = await Read<Pool>(o.PoolId, ct);
        Check(pool.Status == Stage.Open, "Сбор закрыт", 409);
        if (input.Approve)
        {
            await Capacity(pool, o, ct);
            o.Status = Status.Confirmed;
            o.ConfirmedAt = DateTimeOffset.UtcNow;
        }
        else
        {
            o.RejectionReason = Text(input.Reason);
            o.Status = Status.Rejected;
            await ClearCart(o, ct);
        }
        Log(o, o.Status.ToString(), o.RejectionReason);
        Notify(
            input.Approve ? "order.approved" : "order.rejected",
            (await Get<Customer>(o.CustomerId, ct)).MaxUserId,
            new { orderId = o.Id, reason = o.RejectionReason }
        );
        return OrderView.From(await Save(o, ct));
    }

    public async Task<OrderView> Manual(long? id, OrderInput input, CancellationToken ct) =>
        OrderView.From(await WriteOrder(id, input, Source.Manual, null, ct));

    async Task<Order> WriteOrder(
        long? id,
        OrderInput d,
        Source source,
        long? chat,
        CancellationToken ct
    )
    {
        var p = await Read<Pool>(d.PoolId, ct);
        var correction = p.Status is Stage.Closed or Stage.Purchasing;
        if (correction)
            Check(
                id != null && source == Source.Manual && !string.IsNullOrWhiteSpace(d.Reason),
                "Для исправления укажите причину",
                409
            );
        else
            Accepting(p);
        var customer = await Get<Customer>(d.CustomerId, ct);
        Check(customer.IsActive, "Покупатель в архиве");
        Check(
            d.Items is { Length: > 0 and <= 200 }
                && d.Items.All(x =>
                    x != null
                    && x.Quantity is >= 0 and <= 100000
                    && x.WeightGrams is >= 0 and <= 100000000
                    && (x.Quantity > 0 || x.WeightGrams > 0)
                )
        );
        var o = id.HasValue
            ? await Read<Order>(id.Value, ct)
            : new Order
            {
                PoolId = p.Id,
                CustomerId = customer.Id,
                Source = source,
                ChatId = chat,
            };
        Check(
            o.PoolId == p.Id
                && o.CustomerId == customer.Id
                && o.Status is Status.Draft or Status.Confirmed or Status.PendingReview,
            "Заказ нельзя изменить",
            409
        );
        Check(
            o.Status != Status.Draft || id == null || o.Source == Source.Manual,
            "Черновик MAX меняет только покупатель",
            403
        );
        if (o.Status is Status.Confirmed or Status.PendingReview)
        {
            // Исключаем заменяемые строки из расчёта занятого лимита в текущей транзакции.
            var previous = o.Status;
            o.Status = Status.Draft;
            await db.SaveChangesAsync(ct);
            await ReplaceLines(o, p, d, ct);
            await Capacity(p, o, ct);
            if (source == Source.Manual)
                o.Status = previous;
            else
                SubmitForReview(o);
        }
        else
        {
            await ReplaceLines(o, p, d, ct);
            if (source != Source.Manual)
                await Capacity(p, o, ct);
        }
        await Save(o, ct);
        Log(o, id == null ? "Created" : "Updated", d.Reason);
        if (correction)
            await Recalculate(p, ct);
        return o;
    }

    async Task ReplaceLines(Order o, Pool p, OrderInput d, CancellationToken ct)
    {
        o.Notes = d.Notes;
        if (o.DeliveryAddress != d.DeliveryAddress)
        {
            o.DeliveryCity = null;
            o.DistanceKm = o.QuotedDeliveryFee = null;
        }
        o.DeliveryAddress = d.DeliveryAddress;
        if (o.Id != 0)
        {
            Table<Line>().RemoveRange(o.Items);
            o.Items.Clear();
            await db.SaveChangesAsync(ct);
            o.ConfirmAction = Guid.NewGuid();
            o.CancelAction = Guid.NewGuid();
        }
        o.Items = PriceLines(p, d.Items);
        o.EstimatedTotal = o.Items.Sum(x => x.EstimatedPrice);
        o.FinalTotal = o.Items.All(x => x.FinalPrice != null) ? o.EstimatedTotal : null;
        UpdateFee(o);
    }

    static List<Line> PriceLines(Pool p, IEnumerable<ItemInput> items)
    {
        List<Line> lines = [];
        foreach (var item in items.GroupBy(x => x.ProductId))
        {
            var offer = p.Products.SingleOrDefault(x => x.ProductId == item.Key)
                ?? throw new RuleError("Нет такого товара в сборе");
            var count = item.Sum(x => x.Quantity);
            var grams = item.Sum(x => (long)x.WeightGrams);
            Check(
                count == 0 || offer.EstimatedUnitWeightGrams.HasValue,
                offer.Name + " — укажите вес в г или кг"
            );
            Check(grams == 0 || offer.PricePerKg.HasValue, offer.Name + " — только поштучно");
            var weight = (offer.EstimatedUnitWeightGrams ?? 0) * count + grams;
            Check(
                count <= 100000
                    && weight <= 100000000
                    && !(weight > offer.Limit * offer.EstimatedUnitWeightGrams),
                "Слишком много единиц товара"
            );
            lines.Add(
                new()
                {
                    OfferId = offer.Id,
                    Quantity = count,
                    WeightGrams = (int)grams,
                    EstimatedWeightGrams = weight,
                    EstimatedUnitWeightGrams = offer.EstimatedUnitWeightGrams,
                    PricePerKg = offer.PricePerKg,
                    PricePerPiece = offer.PricePerPiece,
                    EstimatedPrice =
                        offer.PricePerPiece * count ?? Price(weight, offer.PricePerKg!.Value),
                    FinalPrice = offer.PricePerPiece * count,
                }
            );
        }
        return lines;
    }

    static void UpdateFee(Order o) => o.DeliveryFee = o.QuotedDeliveryFee ?? 0m;

    public async Task<OrderView> SetDelivery(long id, DeliveryInput input, CancellationToken ct)
    {
        var o = await Read<Order>(id, ct);
        Check(
            o.Status is Status.Draft or Status.Confirmed or Status.InProduction or Status.Ready,
            "Доставка закрыта",
            409
        );
        Check(
            input.DistanceKm is null or >= 0 and <= 50000
                && decimal.Round(input.DistanceKm ?? 0, 3) == (input.DistanceKm ?? 0),
            "Проверьте расстояние"
        );
        Check(
            input.RatePerKm == null || (input.DistanceKm.HasValue && input.Fee == null),
            "Для тарифа укажите расстояние без фиксированной суммы"
        );
        var price = input.Fee ?? input.RatePerKm ?? 0;
        Check(
            price is >= 0 and <= 1000000 && decimal.Round(price, 2) == price,
            "Проверьте цену доставки"
        );
        var fee = input.RatePerKm is decimal rate
            ? decimal.Round(input.DistanceKm!.Value * rate, 2, MidpointRounding.AwayFromZero)
            : input.Fee;
        Check(fee is null or <= 1000000, "Итоговая стоимость доставки не может превышать 1 000 000 ₽");
        o.DeliveryCity = Text(input.City, 100);
        o.DistanceKm = input.DistanceKm;
        o.QuotedDeliveryFee = fee;
        UpdateFee(o);
        Log(o, "DeliveryUpdated");
        if (o.Status == Status.Ready)
            await ReadyNotice(o, ct);
        return OrderView.From(await Save(o, ct));
    }

    async Task ReadyNotice(Order o, CancellationToken ct)
    {
        var target = (await Get<Customer>(o.CustomerId, ct)).MaxUserId;
        if (target == null)
            return;
        // При повторном расчёте не выдаём в аренду устаревшую сумму.
        if (o.Status == Status.Ready)
        {
            var pending = await Table<Notice>()
                .Where(n => n.Kind == "order.ready" && n.Target == target && !n.Done)
                .ToListAsync(ct);
            foreach (var old in pending)
            {
                using var payload = System.Text.Json.JsonDocument.Parse(old.Payload);
                if (payload.RootElement.GetProperty("orderId").GetInt64() != o.Id)
                    continue;
                old.Done = true;
                old.Lease = null;
                old.Error = "superseded";
            }
        }
        var offers = await Table<Offer>()
            .Where(x => x.PoolId == o.PoolId)
            .ToDictionaryAsync(x => x.Id, ct);
        Notify(
            "order.ready",
            target,
            new
            {
                orderId = o.Id,
                o.FinalTotal,
                o.DeliveryFee,
                o.AmountDue,
                items = DisplayLines(o.Items, offers),
            }
        );
    }

    public async Task<OrderView> ChangeOrder(
        long id,
        Status next,
        string? reason,
        CancellationToken ct,
        bool owner = true,
        DateTimeOffset? updatedAt = null
    )
    {
        var o = await Read<Order>(id, ct);
        Check(
            updatedAt == null || o.UpdatedAt == updatedAt,
            "Заказ изменился. Обновите заказ",
            409
        );
        Check(
            !owner || next != Status.Cancelled || o.Status != Status.PendingReview,
            "Отклоните заявку с указанием причины",
            409
        );
        var p = await Read<Pool>(o.PoolId, ct);
        if (!owner)
            Accepting(p);
        if (o.Status == next)
            return OrderView.From(o);
        var now = DateTimeOffset.UtcNow;
        switch (o.Status, next)
        {
            case (Status.Draft, Status.Confirmed):
            case (Status.Draft, Status.PendingReview):
                Check(
                    owner
                        ? o.Source == Source.Manual && next == Status.Confirmed
                        : next == Status.PendingReview,
                    "Подтверждение доступно только покупателю",
                    403
                );
                Accepting(p);
                await Capacity(p, o, ct);
                Check(
                    o.Source == Source.Manual
                        || (
                            o.RecipientFirstName != null
                            && o.RecipientLastName != null
                            && o.RecipientPhone != null
                            && o.DeliveryAddress != null
                        ),
                    "Заполните данные доставки",
                    409
                );
                if (next == Status.Confirmed)
                {
                    o.ConfirmedAt = now;
                    o.CancelAction = Guid.NewGuid();
                }
                else
                    SubmitForReview(o);
                break;
            case (Status.Draft or Status.Confirmed or Status.PendingReview, Status.Cancelled):
                if (owner && p.Status is Stage.Closed or Stage.Purchasing)
                    Text(reason);
                else if (owner)
                    Check(p.Status == Stage.Open, "Заказ уже в производстве или сбор закрыт", 409);
                o.CancelledAt = now;
                if (owner)
                    Notify(
                        "order.cancelled",
                        (await Get<Customer>(o.CustomerId, ct)).MaxUserId,
                        new { orderId = o.Id }
                    );
                break;
            case (Status.InProduction, Status.Ready):
                Check(o.FinalTotal != null, "Сначала взвесьте все позиции", 409);
                await ReadyNotice(o, ct);
                break;
            case (Status.Ready, Status.Delivered):
                Check(p.Status is Stage.InProduction or Stage.Ready, "Сбор ещё не в производстве", 409);
                o.DeliveredAt = now;
                if (settings.NotifyDelivered)
                    Notify(
                        "order.delivered",
                        (await Get<Customer>(o.CustomerId, ct)).MaxUserId,
                        new { orderId = o.Id }
                    );
                break;
            default:
                throw new RuleError("Недопустимый переход заказа", 409);
        }
        if (next is Status.PendingReview or Status.Cancelled || o.Status == Status.Draft)
            await ClearCart(o, ct);
        o.Status = next;
        Log(o, next.ToString(), reason);
        await Save(o, ct);
        if (next == Status.Cancelled && p.Status is Stage.Closed or Stage.Purchasing)
            await Recalculate(p, ct);
        return OrderView.From(o);
    }

    async Task ClearCart(Order o, CancellationToken ct)
    {
        var cart = await Table<MaxCart>()
            .SingleOrDefaultAsync(x => x.DraftId == o.Id || x.EditingOrderId == o.Id, ct);
        if (cart != null)
        {
            cart.Clear();
            cart.Version++;
        }
    }

    public async Task<OrderView> Weigh(long id, WeighInput input, CancellationToken ct)
    {
        var o = await Read<Order>(id, ct);
        Check(o.Status == Status.InProduction, "Взвешивать можно только в производстве", 409);
        Check(
            input.Items is { Length: > 0 }
                && input.Items.All(x => x != null)
                && input.Items.DistinctBy(x => x.ItemId).Count() == input.Items.Length
        );
        foreach (var item in input.Items)
        {
            var l = o.Items.SingleOrDefault(x => x.Id == item.ItemId)
                ?? throw new RuleError("Позиция не найдена");
            l.ActualWeightGrams = Positive(item.ActualWeightGrams);
            l.FinalPrice =
                l.PricePerPiece * l.Quantity ?? Price(item.ActualWeightGrams, l.PricePerKg!.Value);
        }
        o.FinalTotal = o.Items.All(x => x.FinalPrice != null)
            ? o.Items.Sum(x => x.FinalPrice)
            : null;
        UpdateFee(o);
        Log(o, "Weighed");
        return OrderView.From(await Save(o, ct));
    }
}
