using System.Text.Json;

namespace Shop;

public sealed partial class ShopService
{
    static ItemInput[] Contents(MaxCart cart) =>
        JsonSerializer.Deserialize<ItemInput[]>(cart.ItemsJson)!;

    async Task<MaxCart> CartFor(long userId, Pool pool, CancellationToken ct)
    {
        Check(userId > 0);
        Accepting(pool);
        Check(
            !await Table<Customer>().AnyAsync(c => c.MaxUserId == userId && !c.IsActive, ct),
            "Корзина недоступна",
            403
        );
        return await Table<MaxCart>()
            .SingleOrDefaultAsync(x => x.UserId == userId && x.PoolId == pool.Id, ct)
            ?? new MaxCart { UserId = userId, PoolId = pool.Id };
    }

    static CartView ShowCart(MaxCart cart, Pool p, List<Line> lines, Order? draft)
    {
        var items = lines
            .Select(x =>
            {
                var offer = p.Products.Single(y => y.Id == x.OfferId);
                return new CartItem(
                    offer.ProductId,
                    offer.Name,
                    x.Quantity,
                    x.WeightGrams,
                    x.EstimatedWeightGrams,
                    x.EstimatedPrice
                );
            })
            .ToList();
        return new(
            p.Id,
            cart.Version,
            items,
            items.Sum(x => x.EstimatedPrice),
            cart.EditingOrderId,
            cart.DraftId ?? (cart.EditConfirm.HasValue ? cart.EditingOrderId : null),
            draft?.ConfirmAction ?? cart.EditConfirm,
            draft?.CancelAction ?? cart.EditCancel
        );
    }

    public async Task<CartView> GetCart(long userId, CancellationToken ct)
    {
        var pool = await Current(ct);
        var cart = await CartFor(userId, pool, ct);
        return ShowCart(
            cart,
            pool,
            PriceLines(pool, Contents(cart)),
            cart.DraftId is long id ? await Get<Order>(id, ct) : null
        );
    }

    async Task<Order> Editable(long id, MaxCart cart, CancellationToken ct)
    {
        var order = await Table<Order>()
            .Include(x => x.Items)
            .SingleOrDefaultAsync(
                x =>
                    x.Id == id
                    && x.PoolId == cart.PoolId
                    && Table<Customer>()
                        .Any(c => c.Id == x.CustomerId && c.MaxUserId == cart.UserId && c.IsActive),
                ct
            )
            ?? throw new RuleError("Заказ недоступен", 403);
        Check(
            order.Status is Status.Confirmed or Status.PendingReview
                && (!cart.OriginalAction.HasValue || cart.OriginalAction == order.ConfirmAction),
            "Заказ уже изменился",
            409
        );
        return order;
    }

    public async Task<CartView> ChangeCart(CartCommand d, CancellationToken ct)
    {
        Check(d.UserId > 0 && d.PoolId > 0 && d.Version >= 0);
        var key = $"cart:{d.UserId}:{Text(d.EventId)}";
        var prior = await Table<Receipt>().SingleOrDefaultAsync(x => x.Key == key, ct);
        if (prior != null)
            return JsonSerializer.Deserialize<CartView>(prior.Result, Wire)!;
        var pool = await Current(ct);
        Check(pool.Id == d.PoolId, "Сбор изменился", 409);
        var cart = await CartFor(d.UserId, pool, ct);
        Check(d.Version == cart.Version, "Корзина изменилась. Откройте её заново", 409);
        var items = Contents(cart).ToDictionary(x => x.ProductId);
        Order? draft = cart.DraftId is long id ? await Read<Order>(id, ct) : null;
        if (draft != null)
        {
            Check(
                draft.Status == Status.Draft
                    && (await Get<Customer>(draft.CustomerId, ct)).MaxUserId == d.UserId,
                "Черновик недоступен",
                409
            );
        }
        switch (d.Action)
        {
            case "edit":
                Check(items.Count == 0, "Сначала освободите корзину", 409);
                var order = await Editable(d.OrderId ?? 0, cart, ct);
                cart.EditingOrderId = order.Id;
                cart.OriginalAction = order.ConfirmAction;
                foreach (var line in order.Items)
                {
                    var product = pool.Products.Single(x => x.Id == line.OfferId).ProductId;
                    items[product] = new(product, line.Quantity, line.WeightGrams);
                }
                break;
            case "add":
            case "set":
                Check(d.ProductId > 0 && d.Quantity is > 0 and <= 100000 && d.WeightGrams == 0);
                var productId = d.ProductId!.Value;
                var old = items.GetValueOrDefault(productId);
                if (d.Action == "set")
                {
                    Check(old != null, "Позиция удалена", 409);
                    old = null;
                }
                items[productId] = new(
                    productId,
                    d.Quantity + (old?.Quantity ?? 0),
                    d.WeightGrams + (old?.WeightGrams ?? 0)
                );
                break;
            case "remove":
                Check(items.Remove(d.ProductId ?? 0), "Позиция удалена", 409);
                break;
            case "clear":
                items.Clear();
                break;
            case "checkout":
                Check(items.Count > 0, "Корзина пуста", 409);
                Check(
                    items.Values.All(i => i.WeightGrams == 0 && i.Quantity > 0),
                    "В MAX заказы только поштучно",
                    422
                );
                break;
            default:
                throw new RuleError("Неизвестное действие");
        }
        var lines = PriceLines(pool, items.Values);
        if (d.Action is "add" or "set")
        {
            var offer = pool.Products.Single(x => x.ProductId == d.ProductId);
            if (offer.Limit.HasValue)
            {
                var replacing = cart.EditingOrderId is long orderId
                    ? await Editable(orderId, cart, ct)
                    : null;
                await Capacity(pool, [lines.Single(x => x.OfferId == offer.Id)], ct, replacing);
            }
        }
        // Старые кнопки перестают работать при каждом изменении состава.
        if (d.Action != "checkout")
        {
            cart.EditConfirm = cart.EditCancel = null;
            if (draft != null)
            {
                draft.Status = Status.Cancelled;
                draft.CancelledAt = DateTimeOffset.UtcNow;
                draft.ConfirmAction = Guid.NewGuid();
                draft.CancelAction = Guid.NewGuid();
                Log(draft, "CartReplaced");
                cart.DraftId = null;
                draft = null;
            }
        }
        if (items.Count == 0)
            cart.Clear();
        cart.ItemsJson = JsonSerializer.Serialize(items.Values);
        if (d.Action == "checkout")
        {
            Preview preview;
            if (cart.EditingOrderId is long editing)
            {
                var existing = await Editable(editing, cart, ct);
                cart.EditConfirm ??= Guid.NewGuid();
                cart.EditCancel ??= Guid.NewGuid();
                preview = OrderPreview(pool, existing, lines, cart);
            }
            else
            {
                if (draft == null)
                {
                    var customer = await MaxCustomer(d.UserId, null, ct);
                    draft = await WriteOrder(
                        null,
                        new(customer.Id, pool.Id, items.Values.ToArray(), null, null, null),
                        Source.MaxPrivateChat,
                        d.UserId,
                        ct
                    );
                    cart.DraftId = draft.Id;
                }
                await Capacity(pool, draft, ct);
                preview = OrderPreview(pool, draft, lines);
            }
            var response = JsonSerializer.SerializeToElement(preview, Wire);
            Notify(
                "order.reply",
                d.UserId,
                new
                {
                    d.UserId,
                    d.MessageId,
                    d.CallbackId,
                    fromCart = true,
                    response,
                }
            );
        }
        cart.Version++;
        await Save(cart, ct);
        var view = ShowCart(cart, pool, lines, draft);
        Table<Receipt>()
            .Add(
                new()
                {
                    Key = key,
                    UserId = d.UserId,
                    Result = JsonSerializer.Serialize(view, Wire),
                }
            );
        return view;
    }

    // До повторного подтверждения старый заказ остаётся в плане производства.
    async Task<object> ApplyEdit(MaxCart cart, MaxEvent e, CancellationToken ct)
    {
        Check(e.ChatId == e.UserId && e.UserId == cart.UserId, "Чужой заказ", 403);
        var pool = await Read<Pool>(cart.PoolId, ct);
        Accepting(pool);
        var order = await Editable(cart.EditingOrderId!.Value, cart, ct);
        var cancelled = cart.EditCancel == e.ActionId;
        if (!cancelled)
            await WriteOrder(
                order.Id,
                new(
                    order.CustomerId,
                    pool.Id,
                    Contents(cart),
                    order.Notes,
                    order.DeliveryAddress,
                    "Изменено в MAX"
                ),
                Source.MaxPrivateChat,
                e.ChatId,
                ct
            );
        cart.Clear();
        cart.Version++;
        await Save(cart, ct);
        return new
        {
            orderId = order.Id,
            order.Status,
            order.EstimatedTotal,
            editCancelled = cancelled,
        };
    }
}
