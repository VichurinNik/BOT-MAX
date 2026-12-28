using System.Text.Json;
using System.Text.Json.Serialization;

namespace Shop;

public sealed partial class ShopService
{
    static readonly JsonSerializerOptions Wire = new(JsonSerializerDefaults.Web)
    {
        Converters = { new JsonStringEnumConverter() },
    };

    public async Task<object> Menu(CancellationToken ct)
    {
        var p = await Current(ct);
        Accepting(p);
        var ids = p.Products.Select(x => x.ProductId).ToArray();
        var details = await (
            from product in Table<Product>()
            where ids.Contains(product.Id)
            join category in Table<Category>()
                on product.CategoryId equals category.Id
                into categories
            from category in categories.DefaultIfEmpty()
            select new
            {
                product.Id,
                product.Description,
                product.ImageUrl,
                category = category == null ? null : category.Name,
            }
        ).ToDictionaryAsync(x => x.Id, ct);
        var used = (await Plan(p.Id, ct)).ToDictionary(
            x => x.ProductId,
            x => x.EstimatedWeightGrams
        );
        return new
        {
            poolId = p.Id,
            delivery = settings.Delivery,
            p.Name,
            p.Description,
            p.Deadline,
            p.DeliveryDate,
            products = p
                .Products.OrderBy(x => x.Id)
                .Select(x =>
                {
                    var detail = details[x.ProductId];
                    var remaining =
                        x.Limit * x.EstimatedUnitWeightGrams - used.GetValueOrDefault(x.ProductId);
                    return new
                    {
                        x.ProductId,
                        x.Name,
                        detail.Description,
                        detail.ImageUrl,
                        detail.category,
                        x.EstimatedUnitWeightGrams,
                        canOrderPieces = x.EstimatedUnitWeightGrams.HasValue
                            && !(remaining < x.EstimatedUnitWeightGrams),
                        canOrderByWeight = false,
                        x.PricePerKg,
                        x.PricePerPiece,
                        x.Limit,
                        remainingGrams = remaining,
                        available = x.EstimatedUnitWeightGrams.HasValue
                            && !(remaining < x.EstimatedUnitWeightGrams),
                        estimatedUnitPrice = x.PricePerPiece
                            ?? (
                                x.EstimatedUnitWeightGrams is decimal grams
                                    ? Price(grams, x.PricePerKg!.Value)
                                    : (decimal?)null
                            ),
                    };
                }),
        };
    }

    public async Task<object> Mine(long maxUserId, CancellationToken ct)
    {
        Check(maxUserId > 0);
        var orders = await (
            from o in Table<Order>().AsNoTracking().Include(x => x.Items)
            join c in Table<Customer>() on o.CustomerId equals c.Id
            join p in Table<Pool>() on o.PoolId equals p.Id
            where c.MaxUserId == maxUserId
            orderby o.Id descending
            select new
            {
                order = o,
                p.DeliveryDate,
                p.Deadline,
                p.Status,
                c.IsActive,
            }
        )
            .Take(50)
            .ToListAsync(ct);
        var ids = orders.SelectMany(x => x.order.Items).Select(x => x.OfferId).Distinct().ToArray();
        var offers = await Table<Offer>()
            .Where(x => ids.Contains(x.Id))
            .ToDictionaryAsync(x => x.Id, ct);
        return orders.Select(x =>
        {
            var o = x.order;
            var open =
                x.IsActive && x.Status == Stage.Open && !(x.Deadline <= DateTimeOffset.UtcNow);
            var canEdit = open && o.Status is Status.Confirmed or Status.PendingReview;
            var canCancel = canEdit || (open && o.Status == Status.Draft);
            return new
            {
                o.Id,
                o.PoolId,
                o.Status,
                o.RejectionReason,
                o.CreatedAt,
                o.EstimatedTotal,
                o.FinalTotal,
                o.DeliveryFee,
                o.AmountDue,
                x.DeliveryDate,
                canEdit,
                canSetDelivery = canEdit,
                hasDelivery = o.RecipientPhone != null && o.DeliveryAddress != null,
                canCancel,
                confirmAction = open && o.Status == Status.Draft && o.Source != Source.Manual
                    ? o.ConfirmAction
                    : (Guid?)null,
                cancelAction = canCancel ? o.CancelAction : (Guid?)null,
                items = DisplayLines(o.Items, offers),
            };
        });
    }

    static object DisplayLines(IEnumerable<Line> lines, Dictionary<long, Offer> offers) =>
        lines.Select(x => new
        {
            offers[x.OfferId].ProductId,
            offers[x.OfferId].Name,
            productName = offers[x.OfferId].Name,
            x.Quantity,
            x.WeightGrams,
            x.EstimatedWeightGrams,
            x.EstimatedPrice,
            x.PricePerPiece,
            x.PricePerKg,
            x.ActualWeightGrams,
            x.FinalPrice,
        });

    Preview OrderPreview(Pool pool, Order o, List<Line> lines, MaxCart? edit = null) =>
        new(
            settings.Delivery,
            o.Id,
            lines.Sum(x => x.EstimatedPrice),
            edit?.EditConfirm ?? o.ConfirmAction,
            edit?.EditCancel ?? o.CancelAction,
            DisplayLines(lines, pool.Products.ToDictionary(x => x.Id)),
            Status.Draft,
            pool.Id,
            pool.DeliveryDate,
            edit?.EditingOrderId
        );

    async Task<Customer> MaxCustomer(long id, string? name, CancellationToken ct) =>
        await Table<Customer>().SingleOrDefaultAsync(x => x.MaxUserId == id, ct)
        ?? await Save(
            new Customer { MaxUserId = id, DisplayName = Text(name ?? "Покупатель") },
            ct
        );

    /// <summary>Повтор одного события возвращает исходный ответ без новой записи заказа.</summary>
    public async Task<JsonElement> Event(MaxEvent e, CancellationToken ct)
    {
        Check(e.UserId > 0 && e.ChatId != 0);
        var group = e.ChatId != e.UserId;
        Check(!group || e.ChatId == settings.ChatId, "Чат не разрешён", 403);
        var button = e.EventType == "message_callback";
        Check(button || e.EventType == "message_created", "Неизвестный тип события");
        if (
            !button
            && e.Items == null
            && e.Text?.TrimStart().StartsWith("Заказ:", StringComparison.OrdinalIgnoreCase) != true
        )
            return JsonSerializer.SerializeToElement(new { ignored = true });
        var key = $"{e.ChatId}:{e.EventType}:{Text(button ? e.CallbackId : e.MessageId)}";
        var receipt = await Table<Receipt>().SingleOrDefaultAsync(x => x.Key == key, ct);
        if (receipt != null)
        {
            Check(receipt.UserId == e.UserId, "Событие принадлежит другому пользователю", 403);
            return JsonSerializer.Deserialize<JsonElement>(receipt.Result);
        }
        object result;
        var sendReply = true;
        if (button)
        {
            Check(e.ActionId.HasValue);
            var edit = await Table<MaxCart>()
                .SingleOrDefaultAsync(
                    x => x.EditConfirm == e.ActionId || x.EditCancel == e.ActionId,
                    ct
                );
            if (edit != null)
                result = await ApplyEdit(edit, e, ct);
            else
            {
                var order = await Table<Order>()
                    .SingleOrDefaultAsync(
                        x => x.ConfirmAction == e.ActionId || x.CancelAction == e.ActionId,
                        ct
                    )
                    ?? throw new RuleError("Кнопка устарела", 409);
                var customer = await Get<Customer>(order.CustomerId, ct);
                Check(
                    customer.IsActive
                        && customer.MaxUserId == e.UserId
                        && (!group || e.ChatId == order.ChatId),
                    "Чужой заказ",
                    403
                );
                var next = order.ConfirmAction == e.ActionId ? Status.Confirmed : Status.Cancelled;
                if (order.Status == Status.Draft && next == Status.Confirmed)
                {
                    Accepting(await Read<Pool>(order.PoolId, ct));
                    BeginContact(customer, order);
                    sendReply = false;
                    result = new { orderId = order.Id, contactRequired = true };
                }
                else
                {
                    sendReply = order.Status != next;
                    var changed = await ChangeOrder(order.Id, next, null, ct, false);
                    result = new
                    {
                        orderId = changed.Id,
                        changed.Status,
                        changed.EstimatedTotal,
                    };
                }
            }
        }
        else
        {
            var pool = await Current(ct);
            Accepting(pool);
            Check(
                e.Timestamp >= pool.OpenedAt && e.Timestamp <= DateTimeOffset.UtcNow.AddMinutes(2),
                "Сообщение вне срока сбора",
                409
            );
            var names = new Dictionary<string, long>();
            foreach (var product in pool.Products)
            foreach (
                var alias in product.Aliases.Append(product.Name).Select(OrderTextParser.Normalize)
            )
            {
                if (!names.TryAdd(alias, product.ProductId) && names[alias] != product.ProductId)
                    names[alias] = 0;
            }
            Check(!group || e.Items == null, "Корзина доступна в личном чате");
            var items = e.Items ?? parser.Parse(Text(e.Text, 2000), names).Values.ToArray();
            Check(
                items.All(i => i.WeightGrams == 0 && i.Quantity > 0),
                "В MAX заказы только поштучно",
                422
            );
            var customer = await MaxCustomer(e.UserId, e.DisplayName, ct);
            var o = await WriteOrder(
                null,
                new(customer.Id, pool.Id, items, null, null, null),
                group ? Source.MaxGroup : Source.MaxPrivateChat,
                e.ChatId,
                ct
            );
            result = OrderPreview(pool, o, o.Items);
        }
        var json = JsonSerializer.Serialize(result, Wire);
        Table<Receipt>()
            .Add(
                new()
                {
                    Key = key,
                    UserId = e.UserId,
                    Result = json,
                }
            );
        var response = JsonSerializer.Deserialize<JsonElement>(json);
        if (sendReply)
            Notify(
                "order.reply",
                e.ChatId,
                new
                {
                    e.UserId,
                    e.MessageId,
                    e.CallbackId,
                    response,
                }
            );
        return response;
    }

    async Task<bool> ObsoleteReviewNotice(Notice notice, CancellationToken ct)
    {
        if (notice.Kind is not ("order.approved" or "order.reply"))
            return false;
        using var payload = JsonDocument.Parse(notice.Payload);
        var data = payload.RootElement;
        if (notice.Kind == "order.reply")
        {
            data = data.GetProperty("response");
            if (
                !data.TryGetProperty("status", out var status)
                || status.GetString() != nameof(Status.PendingReview)
            )
                return false;
        }
        var order = await Get<Order>(data.GetProperty("orderId").GetInt64(), ct);
        // При повторном одобрении того же заказа старая попытка уже не актуальна.
        return notice.Kind == "order.approved"
            ? order.Status != Status.Confirmed || order.ConfirmedAt > notice.CreatedAt
            : order.Status != Status.PendingReview || order.UpdatedAt > notice.CreatedAt;
    }

    public async Task<List<NoticeView>> Claim(CancellationToken ct)
    {
        var now = DateTimeOffset.UtcNow;
        var batch = await Table<Notice>()
            .Where(x => !x.Done && x.Attempts < 10 && (x.Until == null || x.Until <= now))
            .OrderBy(x => x.Id)
            .Take(20)
            .ToListAsync(ct);
        foreach (var n in batch)
        {
            if (await ObsoleteReviewNotice(n, ct))
            {
                n.Done = true;
                n.Lease = null;
                n.Error = "superseded";
                continue;
            }
            if (n.Attempts > 0 && n.Kind == "pool.opened")
            {
                using var payload = JsonDocument.Parse(n.Payload);
                var pool = await Get<Pool>(
                    payload.RootElement.GetProperty("poolId").GetInt64(),
                    ct
                );
                if (pool.Status != Stage.Open || pool.Deadline <= now)
                {
                    n.Done = true;
                    n.Lease = null;
                    n.Error = "superseded";
                    continue;
                }
            }
            n.Lease = Guid.NewGuid();
            n.Until = now.AddMinutes(2);
            n.Attempts++;
        }
        return batch.Where(n => !n.Done).Select(NoticeView.From).ToList();
    }

    public async Task<object> Acknowledge(long id, Ack ack, CancellationToken ct)
    {
        var n = await Get<Notice>(id, ct);
        Check(n.Lease == ack.Lease && n.Until > DateTimeOffset.UtcNow, "Аренда истекла", 409);
        n.Done = ack.Success;
        n.Error =
            ack.Success ? null
            : ack.Error is { Length: > 0 and <= 64 } error
            && error.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-')
                ? error
            : "send_failed";
        if (!ack.Success && ack.Permanent)
            n.Attempts = 10;
        n.Lease = null;
        n.Until = DateTimeOffset.UtcNow.AddSeconds(n.Attempts >= 10 ? 0 : Math.Pow(2, n.Attempts));
        return new { n.Id, n.Done };
    }
}
