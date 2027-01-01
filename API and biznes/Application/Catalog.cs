namespace Shop;

public sealed partial class ShopService
{
    public async Task<Page<V>> Browse<T, V>(
        Func<T, V> map,
        int? page,
        int? size,
        string? q,
        string? sort,
        CancellationToken ct,
        long? customer = null,
        long? pool = null,
        string? status = null,
        bool includeDrafts = true
    )
        where T : Row
    {
        var n = page ?? 1;
        var take = size ?? 30;
        Check(n is >= 1 and <= 100000 && take is >= 1 and <= 100);
        IQueryable<T> rows = Table<T>().AsNoTracking();
        if (typeof(T) == typeof(Order))
        {
            var orders = Table<Order>().AsNoTracking().Include(x => x.Items).AsQueryable();
            if (customer != null)
                orders = orders.Where(x => x.CustomerId == customer);
            if (pool != null)
                orders = orders.Where(x => x.PoolId == pool);
            if (!includeDrafts)
                orders = orders.Where(x => x.Status != Status.Draft);
            if (status != null)
            {
                Check(Enum.TryParse<Status>(status, true, out var st) && Enum.IsDefined(st));
                orders = orders.Where(x => x.Status == st);
            }
            rows = (IQueryable<T>)orders;
        }
        if (typeof(T) == typeof(Pool))
            rows = rows.Include("Products").Include("Needs").AsSplitQuery();
        if (typeof(T) == typeof(Recipe))
            rows = rows.Include("Items");
        var key = typeof(T) == typeof(Customer) ? "DisplayName" : "Name";
        if (!string.IsNullOrWhiteSpace(q) && typeof(T).GetProperty(key) != null)
            rows = rows.Where(x => EF.Property<string>(x, key).ToLower().Contains(q.ToLower()));
        var ordered = sort switch
        {
            "review" when typeof(T) == typeof(Order) => rows.OrderByDescending(x =>
                    EF.Property<Status>(x, nameof(Order.Status)) == Status.PendingReview
                )
                .ThenByDescending(x => x.Id),
            "asc" => rows.OrderBy(x => x.Id),
            _ => rows.OrderByDescending(x => x.Id),
        };
        return new(
            await rows.CountAsync(ct),
            (await ordered.Skip((n - 1) * take).Take(take).ToListAsync(ct)).Select(map).ToList()
        );
    }

    public async Task<T> Read<T>(long id, CancellationToken ct)
        where T : Row
    {
        IQueryable<T> rows = Table<T>();
        if (typeof(T) == typeof(Pool))
            rows = rows.Include("Products").Include("Needs").AsSplitQuery();
        if (typeof(T) == typeof(Recipe) || typeof(T) == typeof(Order))
            rows = rows.Include("Items");
        return await rows.SingleOrDefaultAsync(x => x.Id == id, ct)
            ?? throw new RuleError("Запись не найдена", 404);
    }

    public async Task Archive<T>(long id, CancellationToken ct)
        where T : ActiveRow
    {
        var x = await Get<T>(id, ct);
        x.IsActive = false;
        await Save(x, ct);
    }

    async Task<T> Edit<T>(long? id, CancellationToken ct)
        where T : ActiveRow, new()
    {
        var row = id.HasValue ? await Get<T>(id.Value, ct) : new T();
        row.IsActive = true;
        return row;
    }

    public async Task<CategoryView> CategoryEdit(long? id, CategoryInput d, CancellationToken ct)
    {
        var x = await Edit<Category>(id, ct);
        x.Name = Text(d.Name);
        return CategoryView.From(await Save(x, ct));
    }

    public async Task<CustomerView> CustomerEdit(long? id, CustomerInput d, CancellationToken ct)
    {
        var x = await Edit<Customer>(id, ct);
        x.DisplayName = Text(d.DisplayName);
        x.FirstName = d.FirstName;
        x.LastName = d.LastName;
        x.PhoneNumber = d.PhoneNumber;
        x.DeliveryAddress = d.DeliveryAddress;
        x.Notes = d.Notes;
        return CustomerView.From(await Save(x, ct));
    }

    public async Task<ProductView> ProductEdit(long? id, ProductInput d, CancellationToken ct)
    {
        var x = await Edit<Product>(id, ct);
        if (d.CategoryId.HasValue)
            Check((await Get<Category>(d.CategoryId.Value, ct)).IsActive);
        x.Name = Text(d.Name);
        x.Description = d.Description;
        x.CategoryId = d.CategoryId;
        x.ImageUrl = d.ImageUrl;
        Check(
            d.PricePerKg.HasValue != d.PricePerPiece.HasValue,
            "Укажите одну цену — за килограмм или за штуку"
        );
        var price = Positive(d.PricePerKg ?? d.PricePerPiece!.Value);
        x.PricePerKg = d.PricePerKg;
        x.PricePerPiece = d.PricePerPiece;
        Check(decimal.Round(price, 2) == price, "Цена должна быть указана с точностью до копейки");
        x.EstimatedUnitWeightGrams = d.EstimatedUnitWeightGrams is decimal grams
            ? Positive(grams)
            : null;
        x.Aliases = (d.Aliases ?? [])
            .Select(a => OrderTextParser.Normalize(Text(a)))
            .Distinct()
            .ToArray();
        return ProductView.From(await Save(x, ct));
    }

    public async Task<IngredientView> IngredientEdit(
        long? id,
        IngredientInput d,
        CancellationToken ct
    )
    {
        var x = await Edit<Ingredient>(id, ct);
        if (id.HasValue && x.Unit != d.Unit)
            Check(
                !await Table<Part>().AnyAsync(p => p.IngredientId == id, ct),
                "Единица уже используется в рецепте"
            );
        x.Name = Text(d.Name);
        x.Category = d.Category;
        x.Notes = d.Notes;
        x.Unit = d.Unit;
        x.Cost = d.Cost;
        Check(d.Cost is null or >= 0);
        return IngredientView.From(await Save(x, ct));
    }

    public async Task<RecipeView> RecipeEdit(long? id, RecipeInput d, CancellationToken ct)
    {
        Check((await Get<Product>(d.ProductId, ct)).IsActive);
        if (id != null)
            Check((await Get<Recipe>(id.Value, ct)).ProductId == d.ProductId);
        Check(d.Items is { Length: > 0 and <= 200 } && d.Items.All(x => x != null));
        var old = await Table<Recipe>().Where(x => x.ProductId == d.ProductId).ToListAsync(ct);
        foreach (var prev in old)
            prev.IsActive = false;
        var r = new Recipe
        {
            ProductId = d.ProductId,
            Name = Text(d.Name),
            YieldGrams = Positive(d.YieldGrams),
            Notes = d.Notes,
            Description = d.Description,
            Version = old.Count == 0 ? 1 : old.Max(x => x.Version) + 1,
        };
        var ingredients = await Table<Ingredient>()
            .Where(x => x.IsActive)
            .ToDictionaryAsync(x => x.Id, ct);
        foreach (var part in d.Items)
        {
            if (!ingredients.TryGetValue(part.IngredientId, out var ingredient))
                throw new RuleError("Нет активного ингредиента");
            Rules.Convert(Positive(part.Quantity), part.Unit, ingredient.Unit);
            r.Items.Add(
                new()
                {
                    IngredientId = part.IngredientId,
                    Quantity = part.Quantity,
                    Unit = part.Unit,
                    Notes = part.Notes,
                }
            );
        }
        return RecipeView.From(await Save(r, ct));
    }

    public async Task DeleteRecipe(long id, CancellationToken ct)
    {
        var recipe = await Table<Recipe>().Include(x => x.Items)
            .SingleOrDefaultAsync(x => x.Id == id, ct);
        if (recipe is null)
            return;

        if (await Table<Offer>().AnyAsync(x => x.RecipeId == id, ct))
            throw new RuleError("Рецепт используется в сборе и нужен для его расчётов.", 409);

        Table<Part>().RemoveRange(recipe.Items);
        Table<Recipe>().Remove(recipe);
        await db.SaveChangesAsync(ct);
    }

    public async Task<List<RecipeView>> Versions(long id, CancellationToken ct)
    {
        var r = await Get<Recipe>(id, ct);
        return (
            await Table<Recipe>()
                .Where(x => x.ProductId == r.ProductId)
                .Include(x => x.Items)
                .OrderByDescending(x => x.Version)
                .ToListAsync(ct)
        )
            .Select(RecipeView.From)
            .ToList();
    }

    public async Task<RecipeView> CopyRecipe(long id, long targetProductId, CancellationToken ct)
    {
        var r = await Read<Recipe>(id, ct);
        return await RecipeEdit(
            null,
            new(
                targetProductId,
                r.Name,
                r.YieldGrams,
                r.Items.Select(x => new PartInput(x.IngredientId, x.Quantity, x.Unit, x.Notes))
                    .ToArray(),
                r.Description,
                r.Notes
            ),
            ct
        );
    }
}
