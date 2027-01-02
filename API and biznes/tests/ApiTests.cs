using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Shop;

public partial class ApiTests
{
    [Fact]
    public async Task ProductionCycle()
    {
        var cs = Environment.GetEnvironmentVariable("SHOP_TEST_DB")
            ?? throw new InvalidOperationException("Нужна отдельная SHOP_TEST_DB");
        var db = new Npgsql.NpgsqlConnectionStringBuilder(cs);
        Assert.EndsWith("_test", db.Database);
        var tag = Guid.NewGuid().ToString("N");
        db.SearchPath = "test_" + tag;
        await using var connection = new Npgsql.NpgsqlConnection(cs);
        await connection.OpenAsync();
        async Task Sql(string sql) =>
            await new Npgsql.NpgsqlCommand(sql, connection).ExecuteNonQueryAsync();
        await Sql("create schema " + db.SearchPath);
        try
        {
            var secret = tag + "Ab3!";
            Environment.SetEnvironmentVariable("ConnectionStrings__Shop", db.ConnectionString);
            Environment.SetEnvironmentVariable("Owner__Password", secret);
            var botSecret = Guid.NewGuid().ToString("N");
            Environment.SetEnvironmentVariable("Bot__Key", botSecret);
            Environment.SetEnvironmentVariable("Bot__ChatId", "-100");
            Environment.SetEnvironmentVariable("Migrate", "true");
            await using var app = new WebApplicationFactory<Program>();
            using var c = app.CreateClient();
            var endpoints = app
                .Services.GetRequiredService<EndpointDataSource>()
                .Endpoints.OfType<RouteEndpoint>()
                .ToArray();
            Assert.NotEmpty(endpoints);
            var publicRoutes = new HashSet<string>
            {
                "/health",
                "/health/ready",
                "/api/v1/auth/login",
                "/api/v1/auth/refresh",
            };
            foreach (var endpoint in endpoints)
            {
                var pathName = endpoint.RoutePattern.RawText!;
                Assert.Equal(
                    publicRoutes.Contains(pathName),
                    endpoint.Metadata.GetMetadata<IAllowAnonymous>() != null
                );
                if (!publicRoutes.Contains(pathName))
                {
                    var access = endpoint.Metadata.GetOrderedMetadata<IAuthorizeData>();
                    Assert.NotEmpty(access);
                    if (pathName.StartsWith("/internal/"))
                        Assert.Contains(access, x => x.Policy == "BotOnly");
                    else
                        Assert.DoesNotContain(access, x => x.Policy == "BotOnly");
                }
            }
            using var bot = app.CreateClient();
            bot.DefaultRequestHeaders.Add("X-Bot-Key", botSecret);
            const string api = "/api/v1/",
                max = "/internal/v1/max/";
            async Task<JsonElement> Send(string path, object? body = null, bool robot = false)
            {
                var client = robot ? bot : c;
                var url = (robot ? max : api) + path;
                var r =
                    body == null
                        ? await client.GetAsync(url)
                        : await client.PostAsJsonAsync(url, body);
                var text = await r.Content.ReadAsStringAsync();
                Assert.True(r.IsSuccessStatusCode, url + " " + r.StatusCode + " " + text);
                return JsonSerializer.Deserialize<JsonElement>(text);
            }
            Assert.Equal(401, (int)(await c.GetAsync(api + "products")).StatusCode);
            Assert.False((await bot.GetAsync(api + "orders")).IsSuccessStatusCode);
            Assert.True((await c.GetAsync("/health/ready")).IsSuccessStatusCode);
            using var guest = app.CreateClient();
            Assert.Equal(401, (int)(await guest.GetAsync("/openapi/v1.json")).StatusCode);
            Assert.Equal(401, (int)(await guest.GetAsync(max + "catalog")).StatusCode);
            Assert.Equal(401, (int)(await bot.GetAsync(api + "auth/me")).StatusCode);
            Assert.Equal(401, (int)(await bot.GetAsync("/openapi/v1.json")).StatusCode);
            var loginResult = await guest.PostAsJsonAsync(
                api + "auth/login",
                new { userName = "owner", password = secret }
            );
            loginResult.EnsureSuccessStatusCode();
            Assert.True(loginResult.Headers.CacheControl?.NoStore);
            Assert.Equal(
                "nosniff",
                loginResult.Headers.GetValues("X-Content-Type-Options").Single()
            );
            var initial = await loginResult.Content.ReadFromJsonAsync<JsonElement>();
            Assert.InRange(initial.GetProperty("expiresIn").GetInt32(), 1, 900);
            var auth = await Send("auth/login", new { userName = "owner", password = secret });
            c.DefaultRequestHeaders.Authorization = new(
                "Bearer",
                auth.GetProperty("accessToken").GetString()
            );
            var schema = await c.GetStringAsync("/openapi/v1.json");
            Assert.Contains("pricePerPiece", schema);
            if (Environment.GetEnvironmentVariable("SHOP_EXPORT_SCHEMA") == "1")
            {
                var document = System.Text.Json.Nodes.JsonNode.Parse(schema)!;
                document["servers"]![0]!["url"] = "http://127.0.0.1:5187/";
                var root = Path.GetFullPath("../../../../", AppContext.BaseDirectory);
                await File.WriteAllTextAsync(
                    Path.Combine(root, "docs", "openapi.json"),
                    document.ToJsonString(new JsonSerializerOptions { WriteIndented = true })
                );
            }
            Assert.Equal(401, (int)(await c.GetAsync(max + "catalog")).StatusCode);
            Assert.Equal(
                401,
                (int)
                    (
                        await guest.PostAsJsonAsync(api + "auth/refresh", new { refreshToken = "" })
                    ).StatusCode
            );
            var product = await Send(
                "products",
                new
                {
                    name = "Краковская",
                    pricePerKg = 500,
                    estimatedUnitWeightGrams = 250,
                    aliases = new[] { "краковской" },
                }
            );
            long Id(JsonElement x) => x.GetProperty("id").GetInt64();
            var p = Id(product);
            var i = Id(await Send("ingredients", new { name = "Ингредиент", unit = "G" }));
            object Recipe(int amount) =>
                new
                {
                    productId = p,
                    name = "Версия",
                    yieldGrams = 10000,
                    items = new[]
                    {
                        new
                        {
                            ingredientId = i,
                            quantity = amount,
                            unit = "Kg",
                        },
                    },
                };
            var firstRecipe = Id(await Send("recipes", Recipe(6)));
            var pool = Id(
                await Send(
                    "order-pools",
                    new { name = "Сбор", products = new[] { new { productId = p, limit = 4 } } }
                )
            );
            string path = $"order-pools/{pool}/";
            await Send(path + "open", new { });
            var pate = Id(
                await Send(
                    "products",
                    new
                    {
                        name = "Паштет",
                        pricePerPiece = 140,
                        estimatedUnitWeightGrams = 300,
                    }
                )
            );
            Assert.Equal(
                422,
                (int)
                    (
                        await c.PostAsJsonAsync(
                            api + "products",
                            new
                            {
                                name = "Ошибка",
                                pricePerKg = 640,
                                pricePerPiece = 140,
                                estimatedUnitWeightGrams = 300,
                            }
                        )
                    ).StatusCode
            );
            var unweighed = await Send("products", new { name = "Карбонат", pricePerKg = 670 });
            Assert.Equal(
                JsonValueKind.Null,
                unweighed.GetProperty("estimatedUnitWeightGrams").ValueKind
            );
            Assert.Equal(
                1000,
                (await Send("catalog", null, true))
                    .GetProperty("delivery")
                    .GetProperty("freeFromRub")
                    .GetDecimal()
            );
            var removable = Id(await Send("recipes", Recipe(7)));
            await Send("recipes", Recipe(7));
            Assert.Equal(409, (int)(await c.DeleteAsync(api + $"recipes/{firstRecipe}/permanent")).StatusCode);
            Assert.Equal(204, (int)(await c.DeleteAsync(api + $"recipes/{removable}/permanent")).StatusCode);
            Assert.Equal(404, (int)(await c.GetAsync(api + $"recipes/{removable}")).StatusCode);
            Assert.Equal(204, (int)(await c.DeleteAsync(api + $"recipes/{removable}/permanent")).StatusCode);
            Assert.Equal(4, (await Send("recipes", Recipe(7))).GetProperty("version").GetInt32());
            // Сбор уже открыт. Изменения каталога не должны менять его предложение.
            async Task UpdateCatalog(decimal price, int grams)
            {
                using var result = await c.PutAsJsonAsync(
                    api + $"products/{p}",
                    new
                    {
                        name = "Краковская",
                        pricePerKg = price,
                        estimatedUnitWeightGrams = grams,
                        aliases = new[] { "краковской" },
                    }
                );
                result.EnsureSuccessStatusCode();
            }
            await UpdateCatalog(615.75m, 320);
            var updated = await Send($"products/{p}");
            Assert.Equal(615.75m, updated.GetProperty("pricePerKg").GetDecimal());
            Assert.Equal(320, updated.GetProperty("estimatedUnitWeightGrams").GetInt32());
            var frozen = (await Send("catalog", null, true)).GetProperty("products")[0];
            Assert.Equal(500, frozen.GetProperty("pricePerKg").GetDecimal());
            Assert.Equal(250, frozen.GetProperty("estimatedUnitWeightGrams").GetInt32());
            var e = new
            {
                eventType = "message_created",
                chatId = -100,
                userId = 9876543210L,
                messageId = "x",
                text = "Заказ: 4 краковской",
                timestamp = DateTimeOffset.UtcNow,
            };
            Assert.Equal(401, (int)(await c.GetAsync(max + "catalog")).StatusCode);
            Assert.True(
                (
                    await Send(
                        "events",
                        new
                        {
                            eventType = "message_created",
                            chatId = -100,
                            userId = e.userId,
                            text = "Когда доставка?",
                        },
                        true
                    )
                )
                    .GetProperty("ignored")
                    .GetBoolean()
            );
            Assert.Equal(
                403,
                (int)
                    (
                        await bot.PostAsJsonAsync(
                            max + "events",
                            new
                            {
                                eventType = "message_created",
                                chatId = -101,
                                userId = e.userId,
                                text = e.text,
                            }
                        )
                    ).StatusCode
            );
            var preview = await Send("events", e, true);
            Assert.Equal(preview.ToString(), (await Send("events", e, true)).ToString());
            var issues = new List<string>();
            var o = preview.GetProperty("orderId").GetInt64();
            if ((await c.PostAsJsonAsync(api + $"orders/{o}/confirm", new { })).IsSuccessStatusCode)
                issues.Add("owner confirmed MAX draft");
            Assert.Equal(500, preview.GetProperty("estimatedTotal").GetDecimal());
            object Button(long user, string callback) =>
                new
                {
                    eventType = "message_callback",
                    chatId = -100,
                    userId = user,
                    callbackId = callback,
                    actionId = preview.GetProperty("confirmAction").GetString(),
                };
            Assert.False(
                (await bot.PostAsJsonAsync(max + "events", Button(7, "bad"))).IsSuccessStatusCode
            );
            await Task.WhenAll(
                Send("events", Button(e.userId, "a"), true),
                Send("events", Button(e.userId, "b"), true)
            );
            Assert.Equal(
                403,
                (int)
                    (
                        await bot.PostAsJsonAsync(
                            max + "contact",
                            new
                            {
                                e.userId,
                                chatId = -10,
                                eventId = "wrong",
                                action = "state",
                            }
                        )
                    ).StatusCode
            );
            await CompleteContact(Send, e.userId, "first", false);
            var reviewPath = $"orders/{o}/review";
            var first = await Send($"orders/{o}");
            Assert.Equal("PendingReview", first.GetProperty("status").GetString());
            Assert.Empty((await Send(path + "production-plan")).EnumerateArray());
            Assert.Empty((await Send(path + "shopping-list")).EnumerateArray());
            Assert.Equal(0, (await Send("analytics/dashboard")).GetProperty("orders").GetInt32());
            Assert.Equal(
                1,
                (await Send($"orders?poolId={pool}&status=PendingReview&sort=review"))
                    .GetProperty("total")
                    .GetInt32()
            );
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + path + "close", new { })).StatusCode
            );
            object Approve(JsonElement row) =>
                new { approve = true, updatedAt = row.GetProperty("updatedAt") };
            async Task FailNotice(JsonElement notice)
            {
                await Send(
                    $"outbox/{Id(notice)}/result",
                    new { lease = notice.GetProperty("lease"), success = false },
                    true
                );
                await Sql(
                    $"UPDATE \"{db.SearchPath}\".\"Notice\" SET \"Until\" = now() - interval '1 minute' WHERE \"Id\"={Id(notice)}"
                );
            }
            var initialBatch = await Send("outbox/claim", new { }, true);
            var initialReply = Assert.Single(initialBatch.EnumerateArray(), x =>
                x.GetProperty("target").GetInt64() == e.userId
            );
            Assert.Equal(
                "PendingReview",
                JsonSerializer
                    .Deserialize<JsonElement>(initialReply.GetProperty("payload").GetString()!)
                    .GetProperty("response")
                    .GetProperty("status")
                    .GetString()
            );
            await FailNotice(initialReply);
            var approved = await Send(reviewPath, Approve(first));
            var approval = Assert.Single(
                (await Send("outbox/claim", new { }, true)).EnumerateArray()
            );
            Assert.Equal("order.approved", approval.GetProperty("kind").GetString());
            Assert.Equal(e.userId, approval.GetProperty("target").GetInt64());
            await FailNotice(approval);
            Assert.Equal("Confirmed", approved.GetProperty("status").GetString());
            Assert.Single((await Send(path + "production-plan")).EnumerateArray());
            var deliveryForm = await Send(
                "contact",
                new
                {
                    userId = e.userId,
                    chatId = e.userId,
                    eventId = "change",
                    action = "start",
                    orderId = o,
                },
                true
            );
            foreach (var step in new[] { "nameCheck", "phoneCheck", "addressCheck", "review" })
            {
                Assert.Equal(step, deliveryForm.GetProperty("step").GetString());
                var choice = new
                {
                    userId = e.userId,
                    chatId = e.userId,
                    eventId = "change-" + step,
                    action = step == "review" ? "save" : "yes",
                    token = deliveryForm.GetProperty("token").GetGuid(),
                };
                deliveryForm = await Send("contact", choice, true);
                if (step == "nameCheck")
                    Assert.Equal(
                        409,
                        (int)
                            (
                                await bot.PostAsJsonAsync(
                                    max + "contact",
                                    choice with
                                    {
                                        eventId = "stale-form",
                                    }
                                )
                            ).StatusCode
                    );
            }
            Assert.Equal("saved", deliveryForm.GetProperty("step").GetString());
            var staleCancel = await bot.PostAsJsonAsync(
                max + "events",
                new
                {
                    eventType = "message_callback",
                    e.chatId,
                    e.userId,
                    callbackId = "old-draft-cancel",
                    actionId = preview.GetProperty("cancelAction"),
                }
            );
            Assert.Equal(409, (int)staleCancel.StatusCode);
            var revised = await Send($"orders/{o}");
            Assert.Equal("PendingReview", revised.GetProperty("status").GetString());
            Assert.Empty((await Send(path + "production-plan")).EnumerateArray());
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + reviewPath, Approve(first))).StatusCode
            );
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + $"orders/{o}/cancel", new { })).StatusCode
            );
            var retry = Assert.Single((await Send("outbox/claim", new { }, true)).EnumerateArray());
            Assert.Equal("order.reply", retry.GetProperty("kind").GetString());
            await FailNotice(retry);
            await Sql(
                $"UPDATE \"{db.SearchPath}\".\"Pool\" SET \"Deadline\" = now() - interval '1 minute' WHERE \"Id\"={pool}"
            );
            await Send(reviewPath, Approve(revised));
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + reviewPath, Approve(revised))).StatusCode
            );
            var latestApproval = Assert.Single(
                (await Send("outbox/claim", new { }, true)).EnumerateArray()
            );
            Assert.Equal("order.approved", latestApproval.GetProperty("kind").GetString());
            await Send(
                $"outbox/{Id(latestApproval)}/result",
                new { lease = latestApproval.GetProperty("lease"), success = true },
                true
            );
            await Send(path + "close", new { });
            if (
                (
                    await bot.PostAsJsonAsync(max + "events", Button(e.userId, "late"))
                ).IsSuccessStatusCode
            )
                issues.Add("late callback");
            var list = await Send(path + "shopping-list");
            Assert.Equal(600, list[0].GetProperty("quantity").GetDecimal());
            await Send(path + "start-production", new { });
            string order = $"orders/{o}/";
            var details = await Send("orders/" + o);
            var line = Id(details.GetProperty("items")[0]);
            var weighed = await Send(
                order + "weigh",
                new { items = new[] { new { itemId = line, actualWeightGrams = 1080 } } }
            );
            Assert.Equal(540, weighed.GetProperty("finalTotal").GetDecimal());
            await Send(order + "ready", new { });
            (
                await c.PutAsJsonAsync(api + order + "delivery", new { city = "Сызрань", fee = 75 })
            ).EnsureSuccessStatusCode();
            await Send(order + "deliver", new { });
            await Send(path + "ready", new { });
            await Send(path + "complete", new { });
            await UpdateCatalog(500, 250);
            Assert.Equal(
                540,
                (await Send("analytics/dashboard")).GetProperty("deliveredTotal").GetDecimal()
            );
            Assert.Equal(
                540,
                (await Send("analytics/dashboard?period=today"))
                    .GetProperty("deliveredTotal")
                    .GetDecimal()
            );
            foreach (
                var report in new[]
                {
                    "customers",
                    "products",
                    "ingredients",
                    "sales",
                    "order-pools",
                }
            )
                Assert.Single((await Send("analytics/" + report)).EnumerateArray());
            var notices = await Send("outbox/claim", new { }, true);
            Assert.DoesNotContain(notices.EnumerateArray(), n =>
                n.GetProperty("kind").GetString() == "order.approved"
            );
            if (notices.GetArrayLength() != 2)
                issues.Add("missing or duplicate outbox reply");
            Assert.Empty((await Send("outbox/claim", new { }, true)).EnumerateArray());
            var ready = notices
                .EnumerateArray()
                .Single(n => n.GetProperty("kind").GetString() == "order.ready");
            var readyPayload = JsonSerializer.Deserialize<JsonElement>(
                ready.GetProperty("payload").GetString()!
            );
            Assert.Equal(615, readyPayload.GetProperty("amountDue").GetDecimal());
            Assert.Equal(
                1080,
                readyPayload.GetProperty("items")[0].GetProperty("actualWeightGrams").GetDecimal()
            );
            Assert.Equal(
                540,
                readyPayload.GetProperty("items")[0].GetProperty("finalPrice").GetDecimal()
            );
            await Sql(
                $"UPDATE \"{db.SearchPath}\".\"Notice\" SET \"Until\" = now() - interval '1 minute' WHERE \"Id\"={Id(ready)}"
            );
            Assert.Equal(
                409,
                (int)
                    (
                        await bot.PostAsJsonAsync(
                            max + $"outbox/{Id(ready)}/result",
                            new { lease = ready.GetProperty("lease"), success = true }
                        )
                    ).StatusCode
            );
            var renewed = (await Send("outbox/claim", new { }, true))[0];
            Assert.Equal(Id(ready), Id(renewed));
            Assert.NotEqual(
                ready.GetProperty("lease").GetGuid(),
                renewed.GetProperty("lease").GetGuid()
            );
            await Send(
                $"outbox/{Id(ready)}/result",
                new
                {
                    lease = renewed.GetProperty("lease"),
                    success = false,
                    error = "max_403",
                    permanent = true,
                },
                true
            );
            Assert.Equal(
                "max_403",
                (await Send("notifications/failed"))[0].GetProperty("error").GetString()
            );
            foreach (var notice in notices.EnumerateArray().Where(x => Id(x) != Id(ready)))
                await Send(
                    $"outbox/{Id(notice)}/result",
                    new { lease = notice.GetProperty("lease"), success = true },
                    true
                );
            var copy = Id(await Send(path + "copy", new { }));
            var path2 = $"order-pools/{copy}/";
            await Send(path2 + "open", new { });
            Assert.False(
                (await c.PostAsJsonAsync(api + path + "open", new { })).IsSuccessStatusCode
            );
            var extra = Id(await Send(path + "copy", new { }));
            Assert.Equal(
                409,
                (int)
                    (await c.PostAsJsonAsync(api + $"order-pools/{extra}/open", new { })).StatusCode
            );
            var privatePreview = await Send(
                "events",
                new
                {
                    eventType = "message_created",
                    userId = e.userId,
                    chatId = e.userId,
                    messageId = "priv",
                    items = new[] { new { productId = p, quantity = 1 } },
                    timestamp = DateTimeOffset.UtcNow,
                },
                true
            );
            await Send(
                "events",
                new
                {
                    eventType = "message_callback",
                    userId = e.userId,
                    chatId = e.userId,
                    callbackId = "priv1",
                    actionId = privatePreview.GetProperty("cancelAction"),
                },
                true
            );
            var client = Id(await Send("customers", new { displayName = "Тест" }));
            object Manual(int count) =>
                new
                {
                    customerId = client,
                    poolId = copy,
                    items = new[] { new { productId = p, quantity = count } },
                    reason = "Уточнение",
                };
            var manual = Id(await Send("orders", Manual(3)));
            await Send($"orders/{manual}/confirm", new { });
            // Два покупателя подают заявки на последнюю свободную штуку.
            async Task<JsonElement> Submit(long user)
            {
                var draft = await Send(
                    "events",
                    e with
                    {
                        userId = user,
                        messageId = $"race-{user}",
                        timestamp = DateTimeOffset.UtcNow,
                        text = "Заказ: 1 краковской",
                    },
                    true
                );
                await Send(
                    "events",
                    new
                    {
                        eventType = "message_callback",
                        e.chatId,
                        userId = user,
                        callbackId = $"contact-{user}",
                        actionId = draft.GetProperty("confirmAction"),
                    },
                    true
                );
                await CompleteContact(Send, user, $"race-{user}", false);
                return await Send($"orders/{draft.GetProperty("orderId").GetInt64()}");
            }
            var contenders = new[] { await Submit(101), await Submit(102) };
            var decisions = await Task.WhenAll(
                contenders.Select(row =>
                    c.PostAsJsonAsync(api + $"orders/{Id(row)}/review", Approve(row))
                )
            );
            Assert.Single(decisions, x => x.IsSuccessStatusCode);
            Assert.Single(decisions, x => (int)x.StatusCode == 409);
            var loser = Array.FindIndex(decisions, x => !x.IsSuccessStatusCode);
            var pending = contenders[loser];
            var review = $"orders/{Id(pending)}/review";
            Assert.Equal(
                Id(pending),
                Id((await Send("orders?sort=review&size=1")).GetProperty("items")[0])
            );
            object Reject(string reason) =>
                new
                {
                    approve = false,
                    updatedAt = pending.GetProperty("updatedAt"),
                    reason,
                };
            foreach (var invalid in new[] { " ", new string('x', 201) })
                Assert.Equal(
                    422,
                    (int)(await c.PostAsJsonAsync(api + review, Reject(invalid))).StatusCode
                );
            var rejected = await Send(review, Reject("Лимит исчерпан"));
            Assert.Equal("Rejected", rejected.GetProperty("status").GetString());
            Assert.Equal("Лимит исчерпан", rejected.GetProperty("rejectionReason").GetString());
            var history = await Send($"customers/{101 + loser}/orders", null, true);
            Assert.Single(history.EnumerateArray());
            Assert.Equal("Лимит исчерпан", history[0].GetProperty("rejectionReason").GetString());
            var refusal = Assert.Single(
                (await Send("outbox/claim", new { }, true)).EnumerateArray(),
                x => x.GetProperty("kind").GetString() == "order.rejected"
            );
            Assert.Equal(101 + loser, refusal.GetProperty("target").GetInt64());
            Assert.Equal(
                "Лимит исчерпан",
                JsonSerializer
                    .Deserialize<JsonElement>(refusal.GetProperty("payload").GetString()!)
                    .GetProperty("reason")
                    .GetString()
            );
            await Send($"orders/{Id(contenders[1 - loser])}/cancel", new { });
            // Заказ создан вручную, но контакты меняет покупатель через MAX.
            var linked = new
            {
                customerId = pending.GetProperty("customerId").GetInt64(),
                poolId = copy,
                items = new[] { new { productId = p, quantity = 1 } },
            };
            var linkedId = Id(await Send("orders", linked));
            await Send($"orders/{linkedId}/confirm", new { });
            var user = 101 + loser;
            var linkedHistory = await Send($"customers/{user}/orders", null, true);
            foreach (var flag in new[] { "canEdit", "canCancel", "canSetDelivery" })
                Assert.True(linkedHistory[0].GetProperty(flag).GetBoolean());
            await Send(
                "contact",
                new
                {
                    userId = user,
                    chatId = user,
                    eventId = "manual-start",
                    action = "start",
                    orderId = linkedId,
                },
                true
            );
            await CompleteContact(Send, user, "manual-contacts", true);
            var linkedPath = $"orders/{linkedId}";
            var linkedPending = await Send(linkedPath);
            Assert.Equal("PendingReview", linkedPending.GetProperty("status").GetString());
            Assert.Equal("Тестовая 2", linkedPending.GetProperty("deliveryAddress").GetString());
            var ownerEdit = await c.PutAsJsonAsync(
                api + linkedPath,
                new
                {
                    linked.customerId,
                    linked.poolId,
                    linked.items,
                    deliveryAddress = "Тестовая 2",
                    notes = "Доставка",
                }
            );
            ownerEdit.EnsureSuccessStatusCode();
            var editedPending = await ownerEdit.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal("PendingReview", editedPending.GetProperty("status").GetString());
            Assert.Equal(
                editedPending.GetProperty("updatedAt").GetDateTimeOffset(),
                (await Send(linkedPath)).GetProperty("updatedAt").GetDateTimeOffset()
            );
            var accepted = await Send(linkedPath + "/review", Approve(editedPending));
            string CancelPath(JsonElement row) =>
                linkedPath
                + "/cancel?updatedAt="
                + Uri.EscapeDataString(row.GetProperty("updatedAt").GetString()!);
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + CancelPath(linkedPending), new { })).StatusCode
            );
            await Send(CancelPath(accepted), new { });
            async Task<long> Grams(int grams) =>
                Id(
                    await Send(
                        "orders",
                        new
                        {
                            customerId = client,
                            poolId = copy,
                            items = new[] { new { productId = p, weightGrams = grams } },
                        }
                    )
                );
            var excess = await Grams(251);
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + $"orders/{excess}/confirm", new { })).StatusCode
            );
            var fits = await Grams(250);
            await Send($"orders/{fits}/confirm", new { });
            var planned = (await Send(path2 + "production-plan"))[0];
            Assert.Equal(3, planned.GetProperty("quantity").GetInt64());
            Assert.Equal(250, planned.GetProperty("weightGrams").GetInt64());
            Assert.Equal(1000, planned.GetProperty("estimatedWeightGrams").GetDecimal());
            await Send($"orders/{fits}/cancel", new { });
            var over = Id(await Send("orders", Manual(2)));
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + $"orders/{over}/confirm", new { })).StatusCode
            );
            await Send(path2 + "close", new { });
            var needId = Id((await Send(path2 + "shopping-list"))[0]);
            (
                await c.PutAsync(api + path2 + $"shopping-list/{needId}?purchased=true", null)
            ).EnsureSuccessStatusCode();
            (await c.PutAsJsonAsync(api + "orders/" + manual, Manual(3))).EnsureSuccessStatusCode();
            if (!(await Send(path2 + "shopping-list"))[0].GetProperty("purchased").GetBoolean())
                issues.Add("purchase lost");
            Assert.Equal(
                525,
                (await Send(path2 + "shopping-list"))[0].GetProperty("quantity").GetDecimal()
            );
            Assert.True(
                (await c.PutAsJsonAsync(api + "orders/" + manual, Manual(2))).IsSuccessStatusCode
            );
            Assert.Equal(
                350,
                (await Send(path2 + "shopping-list"))[0].GetProperty("quantity").GetDecimal()
            );
            await Send($"orders/{manual}/cancel?reason=client", new { });
            Assert.Empty((await Send(path2 + "shopping-list")).EnumerateArray());
            await Send(path2 + "cancel", new { });
            await Send($"order-pools/{extra}/open", new { });
            var race = Id(
                await Send(
                    "orders",
                    new
                    {
                        customerId = client,
                        poolId = extra,
                        items = new[] { new { productId = p, quantity = 2 } },
                    }
                )
            );
            var concurrent = await Task.WhenAll(
                c.PostAsJsonAsync(api + $"orders/{race}/confirm", new { }),
                c.PostAsJsonAsync(api + $"order-pools/{extra}/close", new { })
            );
            Assert.True(concurrent[1].IsSuccessStatusCode);
            Assert.Contains((int)concurrent[0].StatusCode, new[] { 200, 409 });
            Assert.Equal(
                concurrent[0].IsSuccessStatusCode ? 1 : 0,
                (await Send($"order-pools/{extra}/shopping-list")).GetArrayLength()
            );
            var secondProduct = Id(
                await Send(
                    "products",
                    new
                    {
                        name = "Сервелат",
                        pricePerKg = 680,
                        estimatedUnitWeightGrams = 500,
                    }
                )
            );
            await Send(
                "recipes",
                new
                {
                    productId = secondProduct,
                    name = "Тест",
                    yieldGrams = 1000,
                    items = new[]
                    {
                        new
                        {
                            ingredientId = i,
                            quantity = 300,
                            unit = "G",
                        },
                    },
                }
            );
            var joint = Id(
                await Send(
                    "order-pools",
                    new
                    {
                        name = "Два продукта",
                        products = new[]
                        {
                            new { productId = p },
                            new { productId = secondProduct },
                        },
                    }
                )
            );
            await Send($"order-pools/{joint}/open", new { });
            var mixed = Id(
                await Send(
                    "orders",
                    new
                    {
                        customerId = client,
                        poolId = joint,
                        items = new[]
                        {
                            new { productId = p, quantity = 2 },
                            new { productId = secondProduct, quantity = 1 },
                        },
                    }
                )
            );
            await Send($"orders/{mixed}/confirm", new { });
            var combined = await Send($"order-pools/{joint}/shopping-list");
            Assert.Single(combined.EnumerateArray());
            Assert.Equal(500, combined[0].GetProperty("quantity").GetDecimal());
            Assert.Equal("InProduction", (await Send($"order-pools/{joint}/close-and-start", new { })).GetProperty("status").GetString());
            var rows = (await Send($"orders/{mixed}")).GetProperty("items");
            var partial = await Send(
                $"orders/{mixed}/weigh",
                new { items = new[] { new { itemId = Id(rows[0]), actualWeightGrams = 500 } } }
            );
            Assert.Equal(JsonValueKind.Null, partial.GetProperty("finalTotal").ValueKind);
            Assert.Equal(
                409,
                (int)(await c.PostAsJsonAsync(api + $"orders/{mixed}/ready", new { })).StatusCode
            );
            var full = await Send(
                $"orders/{mixed}/weigh",
                new { items = new[] { new { itemId = Id(rows[1]), actualWeightGrams = 500 } } }
            );
            Assert.Equal(590, full.GetProperty("finalTotal").GetDecimal());
            await Send($"recipes/{firstRecipe}/copy?targetProductId={pate}", new { });
            var carbon = Id(unweighed);
            (
                await c.PutAsJsonAsync(
                    api + $"products/{carbon}",
                    new
                    {
                        name = "Карбонат",
                        pricePerKg = 670,
                        estimatedUnitWeightGrams = 500,
                    }
                )
            ).EnsureSuccessStatusCode();
            await Send($"recipes/{firstRecipe}/copy?targetProductId={carbon}", new { });
            var patePool = Id(
                await Send(
                    "order-pools",
                    new
                    {
                        name = "Поштучно",
                        products = new[] { new { productId = pate }, new { productId = carbon } },
                    }
                )
            );
            var patePath = $"order-pools/{patePool}/";
            await Send(patePath + "open", new { });
            foreach (
                var invalid in new[]
                {
                    new
                    {
                        productId = carbon,
                        quantity = 0,
                        weightGrams = 0,
                    },
                    new
                    {
                        productId = pate,
                        quantity = 0,
                        weightGrams = 300,
                    },
                }
            )
            {
                Assert.Equal(
                    422,
                    (int)
                        (
                            await c.PostAsJsonAsync(
                                api + "orders",
                                new
                                {
                                    customerId = client,
                                    poolId = patePool,
                                    items = new[] { invalid },
                                }
                            )
                        ).StatusCode
                );
            }
            foreach (
                var invalidText in new[]
                {
                    "Заказ: 1,5 кг карбонат, паштет 2 штуки",
                    "Заказ: 500 г карбонат",
                }
            )
            {
                Assert.Equal(
                    422,
                    (int)
                        (
                            await bot.PostAsJsonAsync(
                                max + "events",
                                e with
                                {
                                    messageId = Guid.NewGuid().ToString(),
                                    text = invalidText,
                                    timestamp = DateTimeOffset.UtcNow,
                                }
                            )
                        ).StatusCode
                );
            }
            var weightPreview = await Send(
                "events",
                e with
                {
                    messageId = "kg",
                    text = "Заказ: 3 шт. карбонат, паштет 2 штуки",
                    timestamp = DateTimeOffset.UtcNow,
                },
                true
            );
            Assert.Equal(1285, weightPreview.GetProperty("estimatedTotal").GetDecimal());
            await Send(
                "events",
                new
                {
                    eventType = "message_callback",
                    e.chatId,
                    e.userId,
                    callbackId = "kg-confirm",
                    actionId = weightPreview.GetProperty("confirmAction").GetString(),
                },
                true
            );
            await CompleteContact(Send, e.userId, "second", true);
            var oldContact = await Send($"orders/{o}");
            Assert.Equal("+79000000001", oldContact.GetProperty("recipientPhone").GetString());
            Assert.Equal("Тестовая 1", oldContact.GetProperty("deliveryAddress").GetString());
            var weightPath = $"orders/{weightPreview.GetProperty("orderId").GetInt64()}/";
            var weightedOrder = await Send(weightPath.TrimEnd('/'));
            await Send(weightPath + "review", Approve(weightedOrder));
            Assert.Equal(0, weightedOrder.GetProperty("deliveryFee").GetDecimal());
            Assert.Equal(
                weightedOrder.GetProperty("estimatedTotal").GetDecimal(),
                weightedOrder.GetProperty("amountDue").GetDecimal()
            );
            var weightLine = Id(
                weightedOrder
                    .GetProperty("items")
                    .EnumerateArray()
                    .Single(x => x.GetProperty("quantity").GetInt32() == 3)
            );
            async Task<JsonElement> Delivery(object body)
            {
                var response = await c.PutAsJsonAsync(api + weightPath + "delivery", body);
                response.EnsureSuccessStatusCode();
                return JsonSerializer.Deserialize<JsonElement>(
                    await response.Content.ReadAsStringAsync()
                );
            }
            Assert.Equal(
                1405,
                (await Delivery(new { city = "Октябрьск", fee = 120 }))
                    .GetProperty("amountDue")
                    .GetDecimal()
            );
            Assert.Equal(
                1375,
                (
                    await Delivery(
                        new
                        {
                            city = "Сызрань",
                            distanceKm = 4.5m,
                            ratePerKm = 20,
                        }
                    )
                )
                    .GetProperty("amountDue")
                    .GetDecimal()
            );
            Assert.Equal(
                422,
                (int)
                    (
                        await c.PutAsJsonAsync(
                            api + weightPath + "delivery",
                            new
                            {
                                city = "Сызрань",
                                distanceKm = -1,
                                ratePerKm = 10,
                            }
                        )
                    ).StatusCode
            );
            Assert.Equal(
                422,
                (int)(await c.PutAsJsonAsync(
                    api + weightPath + "delivery",
                    new { city = "Сызрань", distanceKm = 200, ratePerKm = 10000 }
                )).StatusCode
            );
            Assert.Equal(90, (await Send(weightPath.TrimEnd('/'))).GetProperty("deliveryFee").GetDecimal());
            var disposable = Id(await Send("orders", new
            {
                customerId = client,
                poolId = patePool,
                items = new[] { new { productId = pate, quantity = 1 } },
            }));
            await Send($"orders/{disposable}/confirm", new { });
            await Sql($"UPDATE {db.SearchPath}.\"Pool\" SET \"Deadline\" = now() - interval '1 minute' WHERE \"Id\" = {patePool}");
            Assert.Equal(
                "Cancelled",
                (await Send($"orders/{disposable}/cancel?reason=Expired", new { })).GetProperty("status").GetString()
            );
            await Sql($"UPDATE {db.SearchPath}.\"Pool\" SET \"Deadline\" = NULL WHERE \"Id\" = {patePool}");
            var pieceOrder = await Send(
                "orders",
                new
                {
                    customerId = client,
                    poolId = patePool,
                    items = new[] { new { productId = pate, quantity = 2 } },
                }
            );
            Assert.Equal(280, pieceOrder.GetProperty("estimatedTotal").GetDecimal());
            var piecePath = $"orders/{Id(pieceOrder)}/";
            var pieceLine = Id(pieceOrder.GetProperty("items")[0]);
            await Send(piecePath + "confirm", new { });
            await Send(patePath + "close", new { });
            await Send(patePath + "start-production", new { });
            var priced = await Send(
                weightPath + "weigh",
                new { items = new[] { new { itemId = weightLine, actualWeightGrams = 1000 } } }
            );
            Assert.Equal(950, priced.GetProperty("finalTotal").GetDecimal());
            Assert.Equal(90, priced.GetProperty("deliveryFee").GetDecimal());
            Assert.Equal(1040, priced.GetProperty("amountDue").GetDecimal());
            var mine = await Send($"customers/{e.userId}/orders", null, true);
            Assert.Equal(1040, mine[0].GetProperty("amountDue").GetDecimal());
            Assert.Equal(
                280,
                (await Send("orders/" + Id(pieceOrder))).GetProperty("finalTotal").GetDecimal()
            );
            var exact = await Send(
                piecePath + "weigh",
                new { items = new[] { new { itemId = pieceLine, actualWeightGrams = 620 } } }
            );
            Assert.Equal(280, exact.GetProperty("finalTotal").GetDecimal());
            await Send(piecePath + "ready", new { });
            await CartCycle(Send, bot, guest, c, patePool, pate, carbon);
            var otherOrders = await Send($"orders?poolId={patePool}");
            var beforePurge = await Send($"orders?poolId={pool}");
            Assert.True(beforePurge.GetProperty("total").GetInt32() > 0);
            Assert.DoesNotContain(
                (await Send("orders?includeDrafts=false&size=100")).GetProperty("items").EnumerateArray(),
                row => row.GetProperty("status").GetString() == "Draft"
            );
            var closedPoolPath = api + path.TrimEnd('/');
            Assert.Equal(204, (int)(await c.DeleteAsync(closedPoolPath + "/data")).StatusCode);
            Assert.Equal(pool, Id(await Send($"order-pools/{pool}")));
            Assert.NotEmpty((await Send($"order-pools/{pool}")).GetProperty("products").EnumerateArray());
            Assert.Equal(0, (await Send($"orders?poolId={pool}")).GetProperty("total").GetInt32());
            Assert.Empty((await Send(path + "shopping-list")).EnumerateArray());
            Assert.Equal(204, (int)(await c.DeleteAsync(closedPoolPath)).StatusCode);
            Assert.Equal(204, (int)(await c.DeleteAsync(closedPoolPath)).StatusCode);
            Assert.Equal(404, (int)(await c.GetAsync(closedPoolPath)).StatusCode);
            Assert.Equal(
                otherOrders.GetProperty("total").GetInt32(),
                (await Send($"orders?poolId={patePool}")).GetProperty("total").GetInt32()
            );
            Assert.Equal(firstRecipe, Id(await Send($"recipes/{firstRecipe}")));
            await Send("auth/refresh", new { refreshToken = auth.GetProperty("refreshToken") });
            Assert.True(issues.Count == 0, string.Join(", ", issues));
            await Send("auth/logout", new { });
            Assert.False(
                (
                    await c.PostAsJsonAsync(
                        api + "auth/refresh",
                        new { refreshToken = auth.GetProperty("refreshToken") }
                    )
                ).IsSuccessStatusCode
            );
            Assert.Equal(401, (int)(await c.GetAsync(api + "orders")).StatusCode);
        }
        finally
        {
            await Sql("drop schema " + db.SearchPath + " cascade");
        }
    }
}
