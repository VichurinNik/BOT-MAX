namespace Shop;

public sealed partial class ShopService
{
    public async Task<List<NoticeView>> Failed(CancellationToken ct) =>
        (
            await Table<Notice>()
                .Where(n => !n.Done && n.Attempts >= 10 && n.Until < DateTimeOffset.UtcNow)
                .OrderByDescending(n => n.Id)
                .Take(100)
                .ToListAsync(ct)
        )
            .Select(NoticeView.From)
            .ToList();

    /// <summary>Заказы относятся к дате создания, стоимость доставки — к дате передачи.</summary>
    public async Task<object> Report(
        string report,
        string? period,
        DateOnly? from,
        DateOnly? to,
        long? poolId,
        CancellationToken ct
    )
    {
        if (poolId.HasValue)
            await Get<Pool>(poolId.Value, ct);
        var today = DateOnly.FromDateTime(
            TimeZoneInfo.ConvertTime(DateTimeOffset.UtcNow, settings.Zone).Date
        );
        if (period != null)
        {
            from = period switch
            {
                "today" => today,
                "week" => today.AddDays(-(((int)today.DayOfWeek + 6) % 7)),
                "month" => new(today.Year, today.Month, 1),
                "year" => new(today.Year, 1, 1),
                _ => throw new RuleError("Период: today, week, month, year"),
            };
            to = today;
        }
        Check(!(to < from) && to != DateOnly.MaxValue);
        DateTimeOffset Boundary(DateOnly date) =>
            TimeZoneInfo.ConvertTimeToUtc(date.ToDateTime(TimeOnly.MinValue), settings.Zone);
        var start = from.HasValue ? Boundary(from.Value) : DateTimeOffset.MinValue;
        var end = to.HasValue ? Boundary(to.Value.AddDays(1)) : DateTimeOffset.MaxValue;
        var source = Table<Order>()
            .AsNoTracking()
            .Where(x =>
                x.Status != Status.Draft
                && x.Status != Status.PendingReview
                && x.Status != Status.Rejected
            );
        if (poolId != null)
            source = source.Where(x => x.PoolId == poolId);
        var delivered = await source
            .Where(x =>
                x.Status == Status.Delivered && x.DeliveredAt >= start && x.DeliveredAt < end
            )
            .Select(x => new
            {
                x.Id,
                x.FinalTotal,
                x.DeliveredAt,
            })
            .ToListAsync(ct);
        if (report == "sales")
            return delivered;
        var all = await source
            .Where(x => x.CreatedAt >= start && x.CreatedAt < end)
            .Include(x => x.Items)
            .ToListAsync(ct);
        var orders = all.Where(x => x.Status != Status.Cancelled).ToList();
        var lines = orders.SelectMany(x => x.Items).ToList();
        var offerIds = lines.Select(x => x.OfferId).Distinct().ToArray();
        var offers = await Table<Offer>()
            .Where(x => offerIds.Contains(x.Id))
            .ToDictionaryAsync(x => x.Id, ct);
        var products = lines
            .GroupBy(x => offers[x.OfferId].ProductId)
            .Select(g => new
            {
                productId = g.Key,
                offers[g.First().OfferId].Name,
                quantity = g.Sum(x => (long)x.Quantity),
                weightGrams = g.Sum(x => (long)x.WeightGrams),
                estimatedGrams = g.Sum(x => x.EstimatedWeightGrams),
                actualGrams = g.Sum(x => x.ActualWeightGrams ?? 0),
            })
            .OrderByDescending(x => x.quantity)
            .ToList();
        var customers = orders
            .GroupBy(x => x.CustomerId)
            .Select(g => new
            {
                customerId = g.Key,
                orders = g.Count(),
                estimatedTotal = g.Sum(x => x.EstimatedTotal),
            })
            .OrderByDescending(x => x.orders)
            .ToList();
        switch (report)
        {
            case "products":
                return products;
            case "customers":
                return customers;
            case "ingredients":
                return await ScaleRecipes(
                    lines
                        .GroupBy(x => offers[x.OfferId].RecipeId!.Value)
                        .ToDictionary(g => g.Key, g => g.Sum(x => x.EstimatedWeightGrams)),
                    ct
                );
            case "order-pools":
                return orders
                    .GroupBy(x => x.PoolId)
                    .Select(g => new
                    {
                        poolId = g.Key,
                        orders = g.Count(),
                        estimatedTotal = g.Sum(x => x.EstimatedTotal),
                    })
                    .ToList();
            case "dashboard":
                return new
                {
                    orders = orders.Count,
                    cancelled = all.Count - orders.Count,
                    uniqueCustomers = customers.Count,
                    repeatCustomers = customers.Count(x => x.orders > 1),
                    customerCount = await Table<Customer>().CountAsync(ct),
                    quantity = lines.Sum(x => (long)x.Quantity),
                    weightGrams = lines.Sum(x => (long)x.WeightGrams),
                    estimatedGrams = lines.Sum(x => x.EstimatedWeightGrams),
                    actualGrams = lines.Sum(x => x.ActualWeightGrams ?? 0),
                    deviationGrams = lines
                        .Where(x => x.ActualWeightGrams != null)
                        .Sum(x => x.ActualWeightGrams!.Value - x.EstimatedWeightGrams),
                    estimatedTotal = orders.Sum(x => x.EstimatedTotal),
                    deliveredTotal = delivered.Sum(x => x.FinalTotal ?? 0),
                    averageCheck = decimal.Round(
                        delivered.Average(x => x.FinalTotal) ?? 0,
                        2,
                        MidpointRounding.AwayFromZero
                    ),
                    popularProduct = products.FirstOrDefault(),
                };
            default:
                throw new RuleError("Нет такого отчёта", 404);
        }
    }
}
