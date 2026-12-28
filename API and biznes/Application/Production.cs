namespace Shop;

public record PlanItem(
    long ProductId,
    string Name,
    long Quantity,
    long WeightGrams,
    decimal EstimatedWeightGrams,
    decimal ActualWeightGrams
);

public record Material(long IngredientId, string Name, Unit Unit, decimal Quantity);

public sealed partial class ShopService
{
    public async Task<List<PlanItem>> Plan(long id, CancellationToken ct)
    {
        await Get<Pool>(id, ct);
        return await (
            from l in Table<Line>()
            join o in Table<Order>() on l.OrderId equals o.Id
            join p in Table<Offer>() on l.OfferId equals p.Id
            where
                o.PoolId == id
                && (
                    o.Status == Status.Confirmed
                    || o.Status == Status.InProduction
                    || o.Status == Status.Ready
                    || o.Status == Status.Delivered
                )
            group l by new { p.ProductId, p.Name } into g
            select new PlanItem(
                g.Key.ProductId,
                g.Key.Name,
                g.Sum(x => (long)x.Quantity),
                g.Sum(x => (long)x.WeightGrams),
                g.Sum(x => x.EstimatedWeightGrams),
                g.Sum(x => x.ActualWeightGrams ?? 0)
            )
        ).ToListAsync(ct);
    }

    public async Task<List<Material>> ScaleRecipes(
        Dictionary<long, decimal> grams,
        CancellationToken ct
    )
    {
        var ids = grams.Keys.ToArray();
        var rows = await (
            from r in Table<Recipe>()
            join part in Table<Part>() on r.Id equals part.RecipeId
            join i in Table<Ingredient>() on part.IngredientId equals i.Id
            where ids.Contains(r.Id)
            select new
            {
                r.Id,
                r.YieldGrams,
                part.Quantity,
                part.Unit,
                Ingredient = i,
            }
        ).ToListAsync(ct);
        Check(rows.DistinctBy(x => x.Id).Count() == ids.Length, "Рецепт отсутствует");
        return rows.GroupBy(x => x.Ingredient.Id)
            .Select(g =>
            {
                var i = g.First().Ingredient;
                var n = g.Sum(x =>
                    Rules.Convert(x.Quantity, x.Unit, i.Unit) * grams[x.Id] / x.YieldGrams
                );
                return new Material(
                    i.Id,
                    i.Name,
                    i.Unit,
                    i.Unit == Unit.Piece ? decimal.Ceiling(n) : n
                );
            })
            .OrderBy(x => x.Name)
            .ToList();
    }

    async Task<List<Material>> Calculate(Pool p, CancellationToken ct)
    {
        var plan = await Plan(p.Id, ct);
        return await ScaleRecipes(
            plan.ToDictionary(
                x => p.Products.Single(y => y.ProductId == x.ProductId).RecipeId!.Value,
                x => x.EstimatedWeightGrams
            ),
            ct
        );
    }

    async Task Recalculate(Pool p, CancellationToken ct)
    {
        var previous = p.Needs.ToDictionary(x => x.IngredientId);
        foreach (var material in await Calculate(p, ct))
        {
            if (!previous.Remove(material.IngredientId, out var row))
            {
                row = new Need { IngredientId = material.IngredientId };
                p.Needs.Add(row);
            }
            if (row.Quantity != material.Quantity || row.Unit != material.Unit)
                row.Purchased = false;
            row.Name = material.Name;
            row.Quantity = material.Quantity;
            row.Unit = material.Unit;
        }
        Table<Need>().RemoveRange(previous.Values);
    }

    public async Task<object> Shopping(long id, CancellationToken ct)
    {
        var p = await Read<Pool>(id, ct);
        Check(p.Status is not (Stage.Draft or Stage.Cancelled), "Сбор недоступен", 409);
        if (p.Status == Stage.Open)
            return await Calculate(p, ct);
        return p.Needs.Select(NeedView.From).ToList();
    }

    public async Task<NeedView> Purchase(long id, long needId, bool purchased, CancellationToken ct)
    {
        var p = await Get<Pool>(id, ct);
        var item = await Get<Need>(needId, ct);
        Check(item.PoolId == id && p.Status is Stage.Closed or Stage.Purchasing);
        item.Purchased = purchased;
        return NeedView.From(await Save(item, ct));
    }
}
