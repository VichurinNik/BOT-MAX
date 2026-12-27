using Microsoft.EntityFrameworkCore;
using Npgsql;
using Xunit;

namespace Shop;

public class RecipeSeedTests
{
    [Fact]
    public async Task DraftsScaleOnceAndPreserveOwnersChanges()
    {
        var cs = new NpgsqlConnectionStringBuilder(
            Environment.GetEnvironmentVariable("SHOP_TEST_DB")
                ?? throw new InvalidOperationException("Нужна SHOP_TEST_DB")
        );
        Assert.EndsWith("_test", cs.Database);
        cs.SearchPath = "recipes_" + Guid.NewGuid().ToString("N");
        await using var conn = new NpgsqlConnection(cs.ConnectionString);
        await conn.OpenAsync();
        async Task Sql(string sql) => await new NpgsqlCommand(sql, conn).ExecuteNonQueryAsync();
        await Sql("CREATE SCHEMA " + cs.SearchPath);
        try
        {
            await using var db = new ShopDb(
                new DbContextOptionsBuilder<ShopDb>().UseNpgsql(cs.ConnectionString).Options
            );
            await db.Database.MigrateAsync();
            var root = Path.GetFullPath("../../../../catalog", AppContext.BaseDirectory);
            var products = System.Text.Json.JsonSerializer.Deserialize<ProductInput[]>(
                await File.ReadAllTextAsync(Path.Combine(root, "syzran.json")),
                System.Text.Json.JsonSerializerOptions.Web
            )!;
            var shop = new ShopService(
                db,
                new OrderTextParser(),
                new Settings(null, TimeZoneInfo.Utc, new DeliveryTerms("Сызрань", 1000))
            );
            foreach (var item in products)
                await shop.ProductEdit(null, item, default);
            var file = Path.Combine(root, "recipes.json");
            await DatabaseSetup.ImportDrafts(db, shop, file);
            db.ChangeTracker.Clear();
            var drafts = await db.Set<Recipe>().Include(x => x.Items).ToListAsync();
            Assert.Equal(3, drafts.Count);
            Assert.All(drafts, r => Assert.False(r.IsActive));
            var weights = await db.Set<Product>()
                .ToDictionaryAsync(x => x.Id, x => x.EstimatedUnitWeightGrams);
            var plan = drafts.ToDictionary(r => r.Id, r => weights[r.ProductId]!.Value);
            var totals = (await shop.ScaleRecipes(plan, default)).ToDictionary(x => x.Name);
            Assert.Equal(12, totals.Count);
            Assert.Equal(Unit.Kg, totals["Мясо"].Unit);
            Assert.Equal(1.78m, totals["Мясо"].Quantity);
            Assert.Equal(5.94m, totals["Фосфат"].Quantity);
            Assert.Equal(4.72m, totals["Арома"].Quantity);
            Assert.Equal(2.56m, totals["ПЧМ"].Quantity);
            var rub = drafts.Single(r => r.Name.Contains("Рубленая"));
            var twice = (await shop.ScaleRecipes(new() { [rub.Id] = 1200 }, default)).ToDictionary(
                x => x.Name
            );
            Assert.Equal(1.36m, twice["Мясо"].Quantity);
            Assert.Equal(1.36m, twice["Кардамон"].Quantity);
            Assert.Equal(Unit.G, twice["Кардамон"].Unit);
            rub.Notes = "Правка владельца";
            await db.SaveChangesAsync();
            await DatabaseSetup.ImportDrafts(db, shop, file);
            db.ChangeTracker.Clear();
            Assert.Equal(3, await db.Set<Recipe>().CountAsync());
            Assert.Equal(12, await db.Set<Ingredient>().CountAsync());
            Assert.Equal(
                "Правка владельца",
                (await db.Set<Recipe>().SingleAsync(x => x.Id == rub.Id)).Notes
            );
        }
        finally
        {
            await Sql("DROP SCHEMA " + cs.SearchPath + " CASCADE");
        }
    }
}
