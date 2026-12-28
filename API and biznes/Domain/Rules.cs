namespace Shop;

public enum Stage
{
    Draft,
    Open,
    Closed,
    Purchasing,
    InProduction,
    Ready,
    Completed,
    Cancelled,
}

public enum Status
{
    Draft,
    Confirmed,
    InProduction,
    Ready,
    Delivered,
    Cancelled,
    PendingReview,
    Rejected,
}

public enum Source
{
    Manual,
    MaxGroup,
    MaxPrivateChat,
}

public enum Unit
{
    G,
    Kg,
    Ml,
    L,
    Cm,
    M,
    Piece,
}

public sealed class RuleError(string message, int status = 422) : Exception(message)
{
    public int StatusCode => status;
}

public static class Rules
{
    public static void Check(
        bool valid,
        string error = "Проверьте параметры запроса",
        int status = 422
    )
    {
        if (!valid)
            throw new RuleError(error, status);
    }

    public static string Text(string? value, int max = 200)
    {
        Check(!string.IsNullOrWhiteSpace(value) && value.Length <= max, "Проверьте текстовое поле");
        return value!.Trim();
    }

    public static decimal Positive(decimal n)
    {
        Check(
            n is > 0 and <= 100000000 && decimal.Round(n, 6) == n,
            "Нужно положительное число до 100 млн с точностью до 6 знаков"
        );
        return n;
    }

    /// <summary>Округляем до копейки только итог одной строки.</summary>
    public static decimal Price(decimal grams, decimal rate) =>
        decimal.Round(Positive(grams) * Positive(rate) / 1000m, 2, MidpointRounding.AwayFromZero);

    public static (decimal Amount, Unit Unit) Base(decimal n, Unit u) =>
        u switch
        {
            Unit.Kg => (n * 1000, Unit.G),
            Unit.L => (n * 1000, Unit.Ml),
            Unit.M => (n * 100, Unit.Cm),
            Unit.G or Unit.Ml or Unit.Cm or Unit.Piece => (n, u),
            _ => throw new RuleError("Неизвестная единица"),
        };

    public static decimal Convert(decimal n, Unit from, Unit to)
    {
        var a = Base(n, from);
        var b = Base(1, to);
        Check(a.Unit == b.Unit, "Несовместимые единицы измерения");
        return a.Amount / b.Amount;
    }

    public static void Transition(Stage a, Stage b) =>
        Check(
            (a, b) switch
            {

                (Stage.Draft, Stage.Open)
                or
                (Stage.Open, Stage.Closed)
                or
                (Stage.Closed, Stage.Purchasing)
                or
                (Stage.Closed or Stage.Purchasing, Stage.InProduction)
                or
                (Stage.InProduction, Stage.Ready)
                or (Stage.Ready, Stage.Completed) => true,
                (Stage.Draft or Stage.Open or Stage.Closed or Stage.Purchasing, Stage.Cancelled) =>
                    true,
                _ => false,
            },
            "Недопустимый переход сбора",
            409
        );
}
