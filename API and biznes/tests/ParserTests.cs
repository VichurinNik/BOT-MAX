using Xunit;

namespace Shop;

public class ParserTests
{
    static readonly Dictionary<string, long> Names = new()
    {
        ["краковской"] = 1,
        ["краковская"] = 1,
        ["сервелат"] = 2,
    };

    [
        Theory,
        InlineData("Заказ: 2 палки краковской"),
        InlineData("заказ: Краковская 2 шт."),
        InlineData("Заказ: 1 краковской\n1 краковской")
    ]
    public void Parse(string text) =>
        Assert.Equal(2, new OrderTextParser().Parse(text, Names)[1].Quantity);

    [Theory]
    [InlineData("Заказ: 1,5 кг краковской, 2 штуки сервелат")]
    [InlineData("Заказ: краковская 500гр, 1кг краковской; сервелат 2")]
    public void Mixed(string text)
    {
        var order = new OrderTextParser().Parse(text, Names);
        Assert.Equal(1500, order[1].WeightGrams);
        Assert.Equal(2, order[2].Quantity);
    }

    [
        Theory,
        InlineData("Заказ: 2 краковской, 1 неизвестный"),
        InlineData("Заказ: краковская"),
        InlineData("Заказ: 0,0001 кг краковской"),
        InlineData("Заказ: 1.5 шт краковской")
    ]
    public void Reject(string text) =>
        Assert.Throws<RuleError>(() => new OrderTextParser().Parse(text, Names));
}
