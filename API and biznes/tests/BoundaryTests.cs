using Xunit;

namespace Shop;

public class BoundaryTests
{
    [Theory]
    [InlineData(Unit.Kg, Unit.G, 1000)]
    [InlineData(Unit.M, Unit.Cm, 100)]
    [InlineData(Unit.L, Unit.Ml, 1000)]
    [InlineData(Unit.Piece, Unit.Piece, 1)]
    public void RoundTrip(Unit source, Unit target, int amount)
    {
        Assert.Equal(amount, Rules.Convert(1, source, target));
        Assert.Equal(1, Rules.Convert(amount, target, source));
    }

    [Theory]
    [InlineData(0, 100)]
    [InlineData(-1, 500)]
    [InlineData(250, 0)]
    [InlineData(250, -10)]
    public void PriceMustBePositive(int grams, int rate) =>
        Assert.Throws<RuleError>(() => Rules.Price(grams, rate));

    [Theory]
    [InlineData(Stage.Draft, Stage.Completed)]
    [InlineData(Stage.Open, Stage.Ready)]
    [InlineData(Stage.InProduction, Stage.Cancelled)]
    [InlineData(Stage.Completed, Stage.Open)]
    [InlineData(Stage.Cancelled, Stage.Open)]
    public void InvalidStage(Stage from, Stage to) =>
        Assert.Equal(409, Assert.Throws<RuleError>(() => Rules.Transition(from, to)).StatusCode);

    [Theory]
    [InlineData("Заказ: 2 краковской, 3 сервелата")]
    [InlineData("  ЗАКАЗ:  Краковская  2; 3 палки сервелата")]
    [InlineData("Заказ:\r\nКраковская 2 шт.\r\nСервелат 3")]
    public void TwoProducts(string text)
    {
        var result = new OrderTextParser().Parse(
            text,
            new()
            {
                ["краковской"] = 1,
                ["краковская"] = 1,
                ["сервелата"] = 2,
                ["сервелат"] = 2,
            }
        );
        Assert.Equal(2, result.Count);
        Assert.Equal(2, result[1].Quantity);
        Assert.Equal(3, result[2].Quantity);
    }

    [Theory]
    [InlineData("Заказ: 1,5 товар")]
    [InlineData("Заказ: 0 товар")]
    [InlineData("Заказ: 2 неоднозначный")]
    [InlineData("Заказ:")]
    [InlineData("Заказ: -1 товар")]
    public void InvalidText(string text) =>
        Assert.Throws<RuleError>(() =>
            new OrderTextParser().Parse(text, new() { ["товар"] = 2, ["неоднозначный"] = 0 })
        );
}
