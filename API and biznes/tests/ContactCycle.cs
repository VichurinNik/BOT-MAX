using System.Text.Json;
using Xunit;

namespace Shop;

public partial class ApiTests
{
    static async Task CompleteContact(
        Func<string, object?, bool, Task<JsonElement>> send,
        long user,
        string prefix,
        bool returning
    )
    {
        var form = await send(
            "contact",
            new
            {
                userId = user,
                chatId = user,
                eventId = prefix,
                action = "state",
            },
            true
        );
        int i = 0;
        async Task Step(string expected, string action, string? value = null)
        {
            Assert.Equal(expected, form.GetProperty("step").GetString());
            var body = new
            {
                userId = user,
                chatId = user,
                eventId = prefix + (++i),
                action,
                value,
                token = form.GetProperty("token").GetGuid(),
            };
            form = await send("contact", body, true);
            var again = await send("contact", body, true);
            Assert.Equal(
                form.GetProperty("step").GetString(),
                again.GetProperty("step").GetString()
            );
        }
        if (returning)
        {
            await Step("nameCheck", "yes");
            await Step("phoneCheck", "phone");
            await Step("phone", "input", "89990000002");
            await Step("addressCheck", "address");
            await Step("address", "input", "Тестовая 2");
        }
        else
        {
            await Step("first", "input", "Иван");
            await Step("last", "input", "Тестов");
            await Step("phone", "input", "123");
            Assert.Equal("phone", form.GetProperty("error").GetString());
            await Step("phone", "input", "8 (900) 000-00-01");
            await Step("address", "input", "Тестовая 1");
        }
        await Step("review", "save");
        Assert.Equal("saved", form.GetProperty("step").GetString());
    }
}
