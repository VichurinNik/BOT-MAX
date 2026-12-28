using System.Net.Http.Json;
using System.Text.Json;
using Xunit;

namespace Shop;

public partial class ApiTests
{
    static async Task CartCycle(
        Func<string, object?, bool, Task<JsonElement>> send,
        HttpClient bot,
        HttpClient guest,
        HttpClient owner,
        long fromPool,
        long pate,
        long carbon
    )
    {
        const long user = 7654;
        const string max = "/internal/v1/max/";
        Task<JsonElement> Get(string path) => send(path, null, true);
        Task<JsonElement> Update(object input) => send("cart", input, true);
        var pool = (await send($"order-pools/{fromPool}/copy", new { }, false))
            .GetProperty("id")
            .GetInt64();
        await send($"order-pools/{pool}/open", new { }, false);
        Assert.Equal(401, (int)(await guest.GetAsync(max + "cart/" + user)).StatusCode);
        var original = await Get("cart/" + user);
        Assert.Equal(0, original.GetProperty("version").GetInt32());
        var add = new
        {
            userId = user,
            poolId = pool,
            eventId = "1",
            action = "add",
            version = 0,
            productId = pate,
            quantity = 2,
        };
        var added = await Update(add);
        Assert.Equal(added.ToString(), (await Update(add)).ToString());
        Assert.Equal(
            409,
            (int)
                (await bot.PostAsJsonAsync(max + "cart", add with { eventId = "stale" })).StatusCode
        );
        Assert.Equal(
            422,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "cart",
                        add with
                        {
                            eventId = "zero",
                            version = 1,
                            quantity = 0,
                        }
                    )
                ).StatusCode
        );
        Assert.Equal(280, (await Get("cart/" + user)).GetProperty("estimatedTotal").GetDecimal());
        Assert.Empty((await Get("cart/2")).GetProperty("items").EnumerateArray());
        Assert.Equal(
            422,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "cart",
                        new
                        {
                            userId = user,
                            poolId = pool,
                            eventId = "grams",
                            action = "add",
                            version = 1,
                            productId = carbon,
                            weightGrams = 500,
                        }
                    )
                ).StatusCode
        );
        var second = await Update(
            new
            {
                userId = user,
                poolId = pool,
                eventId = "2",
                action = "add",
                version = 1,
                productId = carbon,
                quantity = 1,
            }
        );
        Assert.Equal(615, second.GetProperty("estimatedTotal").GetDecimal());
        var checkout = add with { eventId = "3", action = "checkout", version = 2 };
        var pending = await Update(checkout);
        var orderId = pending.GetProperty("orderId").GetInt64();
        Assert.Empty(
            (await send($"order-pools/{pool}/production-plan", null, false)).EnumerateArray()
        );
        var orders = await Get($"customers/{user}/orders");
        var button = new
        {
            eventType = "message_callback",
            chatId = user,
            userId = user,
            callbackId = "cart1",
            actionId = orders[0].GetProperty("confirmAction").GetString(),
        };
        Assert.Equal(
            403,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "events",
                        button with
                        {
                            userId = 5,
                            chatId = 5,
                        }
                    )
                ).StatusCode
        );
        await send("events", button, true);
        await CompleteContact(send, user, "cart", false);
        const long other = 9876543210L;
        var own = await Get($"customers/{user}/orders");
        Assert.Single(own.EnumerateArray());
        Assert.Equal(orderId, own[0].GetProperty("id").GetInt64());
        Assert.True(
            own[0].GetProperty("createdAt").GetDateTimeOffset() > DateTimeOffset.UtcNow.AddHours(-1)
        );
        Assert.DoesNotContain((await Get($"customers/{other}/orders")).EnumerateArray(), o =>
            o.GetProperty("id").GetInt64() == orderId
        );
        Assert.Equal(
            403,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "contact",
                        new
                        {
                            userId = other,
                            chatId = other,
                            eventId = "steal",
                            action = "start",
                            orderId,
                        }
                    )
                ).StatusCode
        );
        var snapshot = await send($"orders/{orderId}", null, false);
        await send(
            $"orders/{orderId}/review",
            new { approve = true, updatedAt = snapshot.GetProperty("updatedAt") },
            false
        );
        var profile = await send(
            $"customers/{snapshot.GetProperty("customerId").GetInt64()}",
            null,
            false
        );
        Assert.Equal(user, profile.GetProperty("maxUserId").GetInt64());
        Assert.Equal("+79000000001", profile.GetProperty("phoneNumber").GetString());
        Assert.Equal("Иван", profile.GetProperty("firstName").GetString());
        Assert.Equal("Тестов", profile.GetProperty("lastName").GetString());
        Assert.Equal("Тестовая 1", profile.GetProperty("deliveryAddress").GetString());
        Assert.Empty((await Get("cart/" + user)).GetProperty("items").EnumerateArray());
        var edit = new
        {
            userId = user,
            poolId = pool,
            eventId = "4",
            action = "edit",
            version = 4,
            orderId,
        };
        Assert.Equal(
            403,
            (int)
                (
                    await bot.PostAsJsonAsync(max + "cart", edit with { userId = 8, version = 0 })
                ).StatusCode
        );
        await Update(edit);
        await Update(add with { action = "remove", version = 5, eventId = "5" });
        var edited = await Update(checkout with { version = 6, eventId = "6" });
        Assert.Equal(
            615,
            (await Get($"customers/{user}/orders"))[0].GetProperty("estimatedTotal").GetDecimal()
        );
        var confirm = button with
        {
            actionId = edited.GetProperty("confirmAction").GetString(),
            callbackId = "editconfirm",
        };
        Assert.Equal(
            403,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "events",
                        confirm with
                        {
                            userId = 5,
                            chatId = 5,
                        }
                    )
                ).StatusCode
        );
        Assert.Equal(
            2,
            (await send($"order-pools/{pool}/production-plan", null, false)).GetArrayLength()
        );
        await send("events", confirm, true);
        Assert.Empty(
            (await send($"order-pools/{pool}/production-plan", null, false)).EnumerateArray()
        );
        var updated = await Get($"customers/{user}/orders");
        Assert.Single(updated.EnumerateArray());
        Assert.Equal("PendingReview", updated[0].GetProperty("status").GetString());
        Assert.Equal(335, updated[0].GetProperty("estimatedTotal").GetDecimal());
        Assert.True(updated[0].GetProperty("canEdit").GetBoolean());
        Assert.Equal(1, updated[0].GetProperty("items")[0].GetProperty("quantity").GetInt32());
        await Update(add with { version = 8, eventId = "7" });
        await Update(add with { version = 9, eventId = "8", action = "set", quantity = 1 });
        await Update(add with { version = 10, eventId = "9", action = "clear" });
        Assert.Empty((await Get("cart/" + user)).GetProperty("items").EnumerateArray());
        await Update(edit with { version = 11, eventId = "edit2" });
        await Update(add with { version = 12, eventId = "add2" });
        var cancelEdit = await Update(checkout with { version = 13, eventId = "checkout2" });
        var cancelled = await send(
            "events",
            button with
            {
                actionId = cancelEdit.GetProperty("cancelAction").GetString(),
                callbackId = "editcancel",
            },
            true
        );
        Assert.True(cancelled.GetProperty("editCancelled").GetBoolean());
        Assert.Equal(
            335,
            (await Get($"customers/{user}/orders"))[0].GetProperty("estimatedTotal").GetDecimal()
        );
        var removed = await send(
            "events",
            button with
            {
                actionId = updated[0].GetProperty("cancelAction").GetString(),
                callbackId = "cancelPending",
            },
            true
        );
        Assert.Equal("Cancelled", removed.GetProperty("status").GetString());
        await Update(add with { version = 15, eventId = "new" });
        var stale = await Update(checkout with { version = 16, eventId = "stalePreview" });
        await Update(add with { version = 17, eventId = "changed" });
        Assert.Equal(
            409,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "events",
                        button with
                        {
                            actionId = stale.GetProperty("confirmAction").GetString(),
                            callbackId = "old",
                        }
                    )
                ).StatusCode
        );
        var last = await Update(checkout with { version = 18, eventId = "finalPreview" });
        var customerId = (await send("orders/" + orderId, null, false))
            .GetProperty("customerId")
            .GetInt64();
        (await owner.DeleteAsync("/api/v1/customers/" + customerId)).EnsureSuccessStatusCode();
        Assert.Equal(
            403,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "events",
                        button with
                        {
                            actionId = last.GetProperty("confirmAction").GetString(),
                            callbackId = "archived",
                        }
                    )
                ).StatusCode
        );
        await send($"order-pools/{pool}/close", new { }, false);
        Assert.Equal(
            409,
            (int)
                (
                    await bot.PostAsJsonAsync(
                        max + "cart",
                        add with
                        {
                            version = 11,
                            eventId = "late",
                        }
                    )
                ).StatusCode
        );
        Assert.False(
            (await Get($"customers/{user}/orders"))[0].GetProperty("canCancel").GetBoolean()
        );
    }
}
