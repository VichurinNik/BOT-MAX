namespace Shop;

public sealed partial class ShopService
{
    public async Task<Pool> Current(CancellationToken ct) =>
        await Table<Pool>()
            .Include(x => x.Products)
            .SingleOrDefaultAsync(x => x.Status == Stage.Open, ct)
        ?? throw new RuleError("Нет открытого сбора", 409);

    public async Task<PoolView> EditPool(long? id, PoolInput d, CancellationToken ct)
    {
        var pool = id.HasValue ? await Read<Pool>(id.Value, ct) : new Pool();
        Check(pool.Status == Stage.Draft, "Менять ассортимент можно только в черновике", 409);
        Check(
            d.Products is { Length: > 0 and <= 200 }
                && d.Products.All(x => x != null && x.Limit is null or > 0)
                && d.Products.DistinctBy(x => x.ProductId).Count() == d.Products.Length
        );
        Check(!(d.ProductionDate > d.DeliveryDate), "Проверьте даты");
        pool.Name = Text(d.Name);
        pool.Description = d.Description;
        pool.Deadline = d.Deadline?.ToUniversalTime();
        pool.ProductionDate = d.ProductionDate;
        pool.DeliveryDate = d.DeliveryDate;
        pool.MaxChatId = settings.ChatId;
        Table<Offer>().RemoveRange(pool.Products);
        pool.Products.Clear();
        foreach (var i in d.Products)
            pool.Products.Add(new() { ProductId = i.ProductId, Limit = i.Limit });
        await Snapshot(pool, false, ct);
        return PoolView.From(await Save(pool, ct));
    }

    async Task Snapshot(Pool pool, bool opening, CancellationToken ct)
    {
        var recipes = await Table<Recipe>()
            .Where(x => x.IsActive)
            .ToDictionaryAsync(x => x.ProductId, ct);
        var products = await Table<Product>()
            .Where(x => x.IsActive)
            .ToDictionaryAsync(x => x.Id, ct);
        foreach (var o in pool.Products)
        {
            if (!products.TryGetValue(o.ProductId, out var p))
                throw new RuleError("Товар недоступен");
            o.Name = p.Name;
            o.Aliases = p.Aliases.ToArray();
            o.PricePerKg = p.PricePerKg;
            o.PricePerPiece = p.PricePerPiece;
            o.EstimatedUnitWeightGrams = p.EstimatedUnitWeightGrams;
            Check(
                o.EstimatedUnitWeightGrams.HasValue || (o.PricePerKg.HasValue && o.Limit == null),
                "Укажите вес штуки для поштучной цены или лимита: " + p.Name
            );
            o.RecipeId = recipes.GetValueOrDefault(p.Id)?.Id;
            if (opening)
                Check(o.RecipeId != null, "Нет рецепта для " + p.Name);
        }
        if (opening)
        {
            var ids = pool.Products.Select(x => x.RecipeId).ToArray();
            Check(
                !await (
                    from part in Table<Part>()
                    join i in Table<Ingredient>() on part.IngredientId equals i.Id
                    where ids.Contains(part.RecipeId) && !i.IsActive
                    select i
                ).AnyAsync(ct),
                "В рецепте архивный ингредиент"
            );
        }
    }

    public async Task<PoolView> CopyPool(long id, CancellationToken ct)
    {
        var original = await Read<Pool>(id, ct);
        return await EditPool(
            null,
            new(
                original.Name,
                original.Products.Select(x => new OfferInput(x.ProductId, x.Limit)).ToArray(),
                original.Description,
                null,
                null,
                null
            ),
            ct
        );
    }

    public async Task<PoolView> Move(long id, Stage next, CancellationToken ct)
    {
        var p = await Read<Pool>(id, ct);
        Transition(p.Status, next);
        var now = DateTimeOffset.UtcNow;
        if (next == Stage.Open)
        {
            Check(
                !await Table<Pool>().AnyAsync(x => x.Status == Stage.Open, ct),
                "Есть открытый сбор",
                409
            );
            Check(!(p.Deadline <= now), "Срок сбора истёк");
            await Snapshot(p, true, ct);
            p.OpenedAt = now;
            Notify(
                "pool.opened",
                p.MaxChatId,
                new
                {
                    poolId = p.Id,
                    delivery = settings.Delivery,
                    p.Name,
                    p.Description,
                    p.Deadline,
                    p.DeliveryDate,
                    products = p.Products.Select(x => new
                    {
                        x.ProductId,
                        x.Name,
                        x.PricePerKg,
                        x.PricePerPiece,
                        x.EstimatedUnitWeightGrams,
                        canOrderPieces = x.EstimatedUnitWeightGrams.HasValue,
                        canOrderByWeight = x.PricePerKg.HasValue,
                    }),
                }
            );
        }
        var orders = await Table<Order>()
            .Where(x =>
                x.PoolId == id && x.Status != Status.Cancelled && x.Status != Status.Rejected
            )
            .ToListAsync(ct);
        Check(
            next != Stage.Closed || orders.All(x => x.Status != Status.PendingReview),
            "Сначала рассмотрите все заявки",
            409
        );
        switch (next)
        {
            case Stage.Closed:
            case Stage.Cancelled:
                p.ClosedAt ??= now;
                await Table<MaxCart>().Where(x => x.PoolId == p.Id).ExecuteDeleteAsync(ct);
                foreach (
                    var x in orders.Where(x => x.Status == Status.Draft || next == Stage.Cancelled)
                )
                {
                    x.Status = Status.Cancelled;
                    x.CancelledAt = now;
                    Log(x, "Cancelled");
                }
                if (next == Stage.Closed)
                    await Recalculate(p, ct);
                if (p.OpenedAt != null)
                    Notify("pool." + next, p.MaxChatId, new { poolId = id });
                break;
            case Stage.InProduction:
                if (settings.NotifyProduction)
                {
                    var recipients = await Table<Customer>()
                        .Where(x => x.MaxUserId != null)
                        .ToDictionaryAsync(x => x.Id, x => x.MaxUserId, ct);
                    foreach (var order in orders)
                        Notify(
                            "order.production",
                            recipients.GetValueOrDefault(order.CustomerId),
                            new { orderId = order.Id }
                        );
                }
                foreach (var x in orders)
                {
                    x.Status = Status.InProduction;
                    Log(x, "InProduction");
                }
                break;
            case Stage.Ready:
                Check(orders.All(x => x.Status == Status.Ready), "Не все заказы готовы", 409);
                break;
            case Stage.Completed:
                Check(
                    orders.All(x => x.Status == Status.Delivered),
                    "Остались недоставленные заказы",
                    409
                );
                p.CompletedAt = now;
                break;
        }
        p.Status = next;
        Log(p, next.ToString());
        return PoolView.From(await Save(p, ct));
    }
}
