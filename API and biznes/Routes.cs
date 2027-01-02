namespace Shop;

public static partial class Routes
{
    public static void Map(RouteGroupBuilder api, RouteGroupBuilder bot)
    {
        api.MapGet(
            "/categories",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Category, CategoryView>(CategoryView.From, page, size, q, sort, ct)
        );
        api.MapGet("/categories/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            CategoryView.From(await s.Read<Category>(id, ct))
        );
        api.MapPost("/categories", (CategoryInput input, ShopService s, CancellationToken ct) =>
            s.CategoryEdit(null, input, ct)
        );
        api.MapPut(
            "/categories/{id:long}",
            (long id, CategoryInput input, ShopService s, CancellationToken ct) =>
                s.CategoryEdit(id, input, ct)
        );
        api.MapDelete(
            "/categories/{id:long}",
            async (long id, ShopService s, CancellationToken ct) =>
            {
                await s.Archive<Category>(id, ct);
                return Results.NoContent();
            }
        );
        api.MapGet(
            "/products",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Product, ProductView>(ProductView.From, page, size, q, sort, ct)
        );
        api.MapGet("/products/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            ProductView.From(await s.Read<Product>(id, ct))
        );
        api.MapPost("/products", (ProductInput input, ShopService s, CancellationToken ct) =>
            s.ProductEdit(null, input, ct)
        );
        api.MapPut(
            "/products/{id:long}",
            (long id, ProductInput input, ShopService s, CancellationToken ct) =>
                s.ProductEdit(id, input, ct)
        );
        api.MapDelete("/products/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
        {
            await s.Archive<Product>(id, ct);
            return Results.NoContent();
        });
        api.MapGet(
            "/ingredients",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Ingredient, IngredientView>(IngredientView.From, page, size, q, sort, ct)
        );
        api.MapGet("/ingredients/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            IngredientView.From(await s.Read<Ingredient>(id, ct))
        );
        api.MapPost("/ingredients", (IngredientInput input, ShopService s, CancellationToken ct) =>
            s.IngredientEdit(null, input, ct)
        );
        api.MapPut(
            "/ingredients/{id:long}",
            (long id, IngredientInput input, ShopService s, CancellationToken ct) =>
                s.IngredientEdit(id, input, ct)
        );
        api.MapDelete(
            "/ingredients/{id:long}",
            async (long id, ShopService s, CancellationToken ct) =>
            {
                await s.Archive<Ingredient>(id, ct);
                return Results.NoContent();
            }
        );
        api.MapGet(
            "/customers",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Customer, CustomerView>(CustomerView.From, page, size, q, sort, ct)
        );
        api.MapGet("/customers/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            CustomerView.From(await s.Read<Customer>(id, ct))
        );
        api.MapPost("/customers", (CustomerInput input, ShopService s, CancellationToken ct) =>
            s.CustomerEdit(null, input, ct)
        );
        api.MapPut(
            "/customers/{id:long}",
            (long id, CustomerInput input, ShopService s, CancellationToken ct) =>
                s.CustomerEdit(id, input, ct)
        );
        api.MapDelete(
            "/customers/{id:long}",
            async (long id, ShopService s, CancellationToken ct) =>
            {
                await s.Archive<Customer>(id, ct);
                return Results.NoContent();
            }
        );
        api.MapGet(
            "/recipes",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Recipe, RecipeView>(RecipeView.From, page, size, q, sort, ct)
        );
        api.MapGet("/recipes/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            RecipeView.From(await s.Read<Recipe>(id, ct))
        );
        api.MapPost("/recipes", (RecipeInput input, ShopService s, CancellationToken ct) =>
            s.RecipeEdit(null, input, ct)
        );
        api.MapPut(
            "/recipes/{id:long}",
            (long id, RecipeInput input, ShopService s, CancellationToken ct) =>
                s.RecipeEdit(id, input, ct)
        );
        api.MapDelete("/recipes/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
        {
            await s.Archive<Recipe>(id, ct);
            return Results.NoContent();
        });
        api.MapDelete("/recipes/{id:long}/permanent", async (
            long id, ShopService s, CancellationToken ct) =>
        {
            await s.DeleteRecipe(id, ct);
            return Results.NoContent();
        });
        api.MapGet(
            "/order-pools",
            (ShopService s, int? page, int? size, string? q, string? sort, CancellationToken ct) =>
                s.Browse<Pool, PoolView>(PoolView.From, page, size, q, sort, ct)
        );
        api.MapGet("/order-pools/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            PoolView.From(await s.Read<Pool>(id, ct))
        );
        api.MapPost("/order-pools", (PoolInput input, ShopService s, CancellationToken ct) =>
            s.EditPool(null, input, ct)
        );
        api.MapPut(
            "/order-pools/{id:long}",
            (long id, PoolInput input, ShopService s, CancellationToken ct) =>
                s.EditPool(id, input, ct)
        );
        api.MapDelete(
            "/order-pools/{id:long}",
            async (long id, ShopService s, CancellationToken ct) =>
            {
                await s.PurgePool(id, removePool: true, ct);
                return Results.NoContent();
            }
        );
        api.MapDelete(
            "/order-pools/{id:long}/data",
            async (long id, ShopService s, CancellationToken ct) =>
            {
                await s.PurgePool(id, removePool: false, ct);
                return Results.NoContent();
            }
        );
        api.MapGet(
            "/orders",
            (
                ShopService s,
                int? page,
                int? size,
                string? q,
                string? sort,
                CancellationToken ct,
                long? customerId,
                long? poolId,
                string? status,
                bool? includeDrafts
            ) =>
                s.Browse<Order, OrderView>(
                    OrderView.From,
                    page,
                    size,
                    q,
                    sort,
                    ct,
                    customerId,
                    poolId,
                    status,
                    includeDrafts ?? true
                )
        );
        api.MapPost(
            "/orders/{id:long}/review",
            (long id, ReviewInput input, ShopService s, CancellationToken ct) =>
                s.Review(id, input, ct)
        );
        api.MapPut(
            "/orders/{id:long}/delivery",
            (long id, DeliveryInput input, ShopService s, CancellationToken ct) =>
                s.SetDelivery(id, input, ct)
        );
        api.MapGet("/orders/{id:long}", async (long id, ShopService s, CancellationToken ct) =>
            OrderView.From(await s.Read<Order>(id, ct))
        );
        api.MapGet("/recipes/{id:long}/versions", (long id, ShopService s, CancellationToken ct) =>
            s.Versions(id, ct)
        );
        api.MapPost(
            "/recipes/{id:long}/copy",
            (long id, long targetProductId, ShopService s, CancellationToken ct) =>
                s.CopyRecipe(id, targetProductId, ct)
        );
        api.MapPost(
            "/recipes/{id:long}/calculate",
            (long id, Scale input, ShopService s, CancellationToken ct) =>
                s.ScaleRecipes(new() { [id] = Rules.Positive(input.Grams) }, ct)
        );
        api.MapGet("/order-pools/current", async (ShopService s, CancellationToken ct) =>
            PoolView.From(await s.Current(ct))
        );
        var pools = api.MapGroup("/order-pools/{id:long}");
        pools.MapPost("/copy", (long id, ShopService s, CancellationToken ct) =>
            s.CopyPool(id, ct)
        );
        pools.MapPost("/close-and-start", async (long id, ShopService s, CancellationToken ct) =>
        {
            await s.Move(id, Stage.Closed, ct);
            return await s.Move(id, Stage.InProduction, ct);
        });
        pools.MapGet("/shopping-list", (long id, ShopService s, CancellationToken ct) =>
            s.Shopping(id, ct)
        );
        pools.MapPut(
            "/shopping-list/{needId:long}",
            (long id, long needId, bool purchased, ShopService s, CancellationToken ct) =>
                s.Purchase(id, needId, purchased, ct)
        );
        pools.MapGet("/production-plan", (long id, ShopService s, CancellationToken ct) =>
            s.Plan(id, ct)
        );
        foreach (
            var (action, stage) in new Dictionary<string, Stage>
            {
                { "open", Stage.Open },
                { "close", Stage.Closed },
                { "purchasing", Stage.Purchasing },
                { "start-production", Stage.InProduction },
                { "ready", Stage.Ready },
                { "complete", Stage.Completed },
                { "cancel", Stage.Cancelled },
            }
        )
            pools.MapPost("/" + action, (long id, ShopService s, CancellationToken ct) =>
                s.Move(id, stage, ct)
            );
        api.MapPost("/orders", (OrderInput input, ShopService s, CancellationToken ct) =>
            s.Manual(null, input, ct)
        );
        api.MapPut(
            "/orders/{id:long}",
            (long id, OrderInput input, ShopService s, CancellationToken ct) =>
                s.Manual(id, input, ct)
        );
        api.MapPost(
            "/orders/{id:long}/weigh",
            (long id, WeighInput input, ShopService s, CancellationToken ct) =>
                s.Weigh(id, input, ct)
        );
        api.MapPost(
            "/orders/{id:long}/cancel",
            (
                long id,
                string? reason,
                DateTimeOffset? updatedAt,
                ShopService s,
                CancellationToken ct
            ) => s.ChangeOrder(id, Status.Cancelled, reason, ct, updatedAt: updatedAt)
        );
        foreach (
            var (action, status) in new Dictionary<string, Status>
            {
                { "confirm", Status.Confirmed },
                { "ready", Status.Ready },
                { "deliver", Status.Delivered },
            }
        )
            api.MapPost(
                "/orders/{id:long}/" + action,
                (long id, string? reason, ShopService s, CancellationToken ct) =>
                    s.ChangeOrder(id, status, reason, ct)
            );
        pools.MapGet(
            "/orders",
            (long id, int? page, int? size, ShopService s, CancellationToken ct) =>
                s.Browse<Order, OrderView>(OrderView.From, page, size, null, null, ct, pool: id)
        );
        api.MapGet(
            "/customers/{id:long}/orders",
            (long id, int? page, int? size, ShopService s, CancellationToken ct) =>
                s.Browse<Order, OrderView>(OrderView.From, page, size, null, null, ct, id)
        );
        bot.MapPost("/contact", (ContactInput input, ShopService s, CancellationToken ct) =>
            s.Contact(input, ct)
        );
        bot.MapGet("/cart/{userId:long}", (long userId, ShopService s, CancellationToken ct) =>
            s.GetCart(userId, ct)
        );
        bot.MapPost("/cart", (CartCommand input, ShopService s, CancellationToken ct) =>
            s.ChangeCart(input, ct)
        );
        bot.MapPost("/events", (MaxEvent input, ShopService s, CancellationToken ct) =>
            s.Event(input, ct)
        );
        bot.MapGet("/catalog", (ShopService s, CancellationToken ct) => s.Menu(ct));
        bot.MapGet("/current-pool", (ShopService s, CancellationToken ct) => s.Menu(ct));
        bot.MapGet(
            "/customers/{maxUserId:long}/orders",
            (long maxUserId, ShopService s, CancellationToken ct) => s.Mine(maxUserId, ct)
        );
        bot.MapPost("/outbox/claim", (ShopService s, CancellationToken ct) => s.Claim(ct));
        bot.MapPost(
            "/outbox/{id:long}/result",
            (long id, Ack input, ShopService s, CancellationToken ct) =>
                s.Acknowledge(id, input, ct)
        );
        api.MapGet(
            "/analytics/{report}",
            (
                string report,
                string? period,
                DateOnly? from,
                DateOnly? to,
                long? poolId,
                ShopService s,
                CancellationToken ct
            ) => s.Report(report, period, from, to, poolId, ct)
        );
        pools.MapGet("/summary", (long id, ShopService s, CancellationToken ct) =>
            s.Report("dashboard", null, null, null, id, ct)
        );
        api.MapGet("/notifications/failed", (ShopService s, CancellationToken ct) => s.Failed(ct));
    }
}
