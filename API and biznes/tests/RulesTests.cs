using Xunit;

namespace Shop;

public class RulesTests
{
    [Theory, InlineData(1080, 500, 540), InlineData(250, 500, 125), InlineData(1, 5, 0.01)]
    public void Price(int g, int rate, decimal result) =>
        Assert.Equal(result, Rules.Price(g, rate));

    [Fact]
    public void Mass() => Assert.Equal(600, Rules.Base(0.6m, Unit.Kg).Amount);

    [Fact]
    public void WrongUnit() => Assert.Throws<RuleError>(() => Rules.Convert(2, Unit.L, Unit.G));

    [Fact]
    public void ClosedCannotReopen() =>
        Assert.Throws<RuleError>(() => Rules.Transition(Stage.Closed, Stage.Open));
}
