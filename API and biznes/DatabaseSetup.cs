using Microsoft.EntityFrameworkCore;
using Npgsql;

namespace Shop;

/// <summary>Однократная подготовка выделенного кластера Compose до запуска веб-процесса.</summary>
public static class DatabaseSetup
{
    public static string Connection(IConfiguration cfg)
    {
        var cs = new NpgsqlConnectionStringBuilder(
            cfg.GetConnectionString("Shop")
                ?? throw new InvalidOperationException("Укажите ConnectionStrings__Shop")
        );
        if (cfg["DatabasePassword"] is { Length: > 0 } password)
            cs.Password = password;
        return cs.ConnectionString;
    }

    sealed record Draft(
        string Product,
        decimal YieldGrams,
        decimal MeatKg,
        Dictionary<string, decimal> IngredientsGrams
    );

    // Вызывается внутри транзакции импорта под блокировкой каталога.
    public static async Task ImportDrafts(ShopDb db, ShopService shop, string file)
    {
        await using var stream = File.OpenRead(file);
        var drafts = await System.Text.Json.JsonSerializer.DeserializeAsync<Draft[]>(
            stream,
            System.Text.Json.JsonSerializerOptions.Web
        ) ?? throw new InvalidDataException("Пустые раскладки");
        foreach (var draft in drafts)
        {
            var matches = await db.Set<Product>()
                .Where(p => p.Name == draft.Product && p.IsActive)
                .Take(2)
                .ToListAsync();
            if (matches.Count != 1 || matches[0].EstimatedUnitWeightGrams != draft.YieldGrams)
                continue;
            var product = matches[0];
            if (await db.Set<Recipe>().AnyAsync(r => r.ProductId == product.Id))
                continue;
            var parts = new List<PartInput>();
            var amounts = draft.IngredientsGrams.Prepend(
                new KeyValuePair<string, decimal>("Мясо", draft.MeatKg)
            );
            var names = amounts.Select(x => x.Key).ToArray();
            var existing = await db.Set<Ingredient>()
                .Where(i => names.Contains(i.Name))
                .ToListAsync();
            if (
                existing.Any(i => !i.IsActive || i.Unit is not (Unit.Kg or Unit.G))
                || existing.DistinctBy(i => i.Name).Count() != existing.Count
            )
            {
                Console.WriteLine(
                    "Пропущен черновик {0}. Проверьте справочник ингредиентов.",
                    product.Name
                );
                continue;
            }
            var known = existing.ToDictionary(i => i.Name, i => i.Id);
            foreach (var (name, amount) in amounts)
            {
                var unit = name == "Мясо" ? Unit.Kg : Unit.G;
                if (!known.TryGetValue(name, out var id))
                    id = (
                        await shop.IngredientEdit(null, new(name, unit, null, null, null), default)
                    ).Id;
                parts.Add(new(id, amount, unit, null));
            }
            var recipe = await shop.RecipeEdit(
                null,
                new(
                    product.Id,
                    "Черновик — " + product.Name,
                    draft.YieldGrams,
                    parts.ToArray(),
                    "Раскладка на одну палку",
                    "Перед применением сверить выход, состав и единицы с владельцем. Мясо в кг, остальные ингредиенты в г."
                ),
                default
            );
            var row = await db.Set<Recipe>().FindAsync(recipe.Id);
            row!.IsActive = false;
            await db.SaveChangesAsync();
        }
    }

    public static async Task Prepare(WebApplication app)
    {
        var cfg = app.Configuration;
        var password = cfg["RuntimePassword"];
        if (
            password is null
            || password.Trim().Length < 32
            || password == cfg["DatabasePassword"]
            || password == cfg["Owner:Password"]
            || cfg["DatabasePassword"] == cfg["Owner:Password"]
        )
            throw new InvalidOperationException(
                "Нужны разные пароли. APP_DB_PASSWORD должен содержать минимум 32 символа."
            );

        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<ShopDb>();
        await db.Database.MigrateAsync();
        if (
            string.IsNullOrEmpty(cfg["Owner:Password"])
            && !await db.Users.AnyAsync(u => u.UserName == "owner")
        )
            throw new InvalidOperationException("Задайте OWNER_PASSWORD при первом запуске");
        await Auth.Initialize(app);
        if (cfg["CatalogFile"] is { Length: > 0 } file)
        {
            await using var import = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlRawAsync("SELECT pg_advisory_xact_lock(52493471)");
            if (!await db.Set<Product>().AnyAsync())
            {
                await using var stream = File.OpenRead(file);
                var items = await System.Text.Json.JsonSerializer.DeserializeAsync<ProductInput[]>(
                    stream,
                    System.Text.Json.JsonSerializerOptions.Web
                ) ?? throw new InvalidDataException("Пустой прайс");
                var shop = scope.ServiceProvider.GetRequiredService<ShopService>();
                foreach (var item in items)
                    await shop.ProductEdit(null, item, CancellationToken.None);
            }
            if (cfg["RecipeFile"] is { Length: > 0 } recipes)
                await ImportDrafts(
                    db,
                    scope.ServiceProvider.GetRequiredService<ShopService>(),
                    recipes
                );
            await import.CommitAsync();
        }
        await using var connection = new NpgsqlConnection(Connection(cfg));
        await connection.OpenAsync();
        await using var transaction = await connection.BeginTransactionAsync();
        await using var set = new NpgsqlCommand(
            "SELECT set_config('shop.runtime_password', $1, true)",
            connection
        );
        set.Parameters.AddWithValue(password);
        await set.ExecuteNonQueryAsync();

        const string sql = """
            DO $setup$
            BEGIN
                IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'shop_api') THEN
                    CREATE ROLE shop_api LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
                    COMMENT ON ROLE shop_api IS 'SausageShop runtime';
                ELSIF NOT EXISTS (
                    SELECT FROM pg_roles WHERE rolname = 'shop_api'
                      AND shobj_description(oid, 'pg_authid') = 'SausageShop runtime'
                      AND NOT (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)
                ) THEN
                    RAISE EXCEPTION 'Unexpected existing shop_api role';
                END IF;
                EXECUTE format('ALTER ROLE shop_api PASSWORD %L',current_setting('shop.runtime_password'));
            END $setup$;
            GRANT USAGE ON SCHEMA public TO shop_api;
            GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO shop_api;
            GRANT SELECT ON "__EFMigrationsHistory", "AspNetUserClaims", "AspNetUsers" TO shop_api;
            GRANT SELECT, INSERT, UPDATE ON "AspNetUserTokens" TO shop_api;
            GRANT UPDATE ON "AspNetUsers" TO shop_api;
            GRANT SELECT, INSERT, UPDATE ON "Category", "Customer", "Ingredient", "Product",
                "Recipe", "Part", "Pool", "Order", "Notice", "Offer", "Line", "Need" TO shop_api;
            GRANT DELETE ON "Line", "Offer", "Need", "Pool", "Order",
                "History", "Receipt", "Notice", "Recipe", "Part" TO shop_api;
            GRANT SELECT, INSERT, UPDATE, DELETE ON "MaxCart" TO shop_api;
            GRANT SELECT, INSERT ON "Receipt", "History" TO shop_api;
            """;
        await using var grants = new NpgsqlCommand(sql, connection);
        await grants.ExecuteNonQueryAsync();
        if (cfg["BackupPassword"] is { Length: >= 32 } backup)
        {
            await using var configBackup = new NpgsqlCommand(
                "SELECT set_config('shop.backup_password', $1, true)",
                connection
            );
            configBackup.Parameters.AddWithValue(backup);
            await configBackup.ExecuteNonQueryAsync();
            await using var backupGrants = new NpgsqlCommand(
                """
DO $job$
BEGIN
 IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='shop_reader') THEN
   CREATE ROLE shop_reader LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION;
   COMMENT ON ROLE shop_reader IS 'SausageShop backup';
 ELSIF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='shop_reader' AND shobj_description(oid,'pg_authid')='SausageShop backup' AND NOT (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)) THEN
   RAISE EXCEPTION 'Unexpected existing backup role';
 END IF;
 EXECUTE format('ALTER ROLE shop_reader PASSWORD %L',current_setting('shop.backup_password'));
END $job$;
GRANT USAGE ON SCHEMA public TO shop_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO shop_reader;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO shop_reader;
""",
                connection
            );
            await backupGrants.ExecuteNonQueryAsync();
        }
        await transaction.CommitAsync();
    }
}
