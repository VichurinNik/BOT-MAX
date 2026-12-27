using System.Globalization;
using System.Text.RegularExpressions;

namespace Shop;

public interface IOrderTextParser
{
    Dictionary<long, ItemInput> Parse(string input, Dictionary<string, long> names);
}

public sealed class OrderTextParser : IOrderTextParser
{
    public static string Normalize(string s) =>
        Regex.Replace(s.Trim().ToLowerInvariant().Replace('ё', 'е'), @"\s+", " ");

    const string Amount =
        @"(?<n>[0-9]{1,9}(?:\.[0-9]{1,3})?)(?:\s*(?<unit>кг|килограмм(?:а|ов)?|г|гр|грамм(?:а|ов)?|шт|штук[аи]?|палка|палки|палок)\.?)?";
    static readonly Regex Position = new(
        $@"^(?:{Amount}\s+(?<name>.+)|(?<name>.+?)\s+{Amount})$",
        RegexOptions.CultureInvariant,
        TimeSpan.FromMilliseconds(100)
    );

    public Dictionary<long, ItemInput> Parse(string input, Dictionary<string, long> names)
    {
        Check(
            input is { Length: > 0 and <= 2000 }
                && input.TrimStart().StartsWith("Заказ:", StringComparison.OrdinalIgnoreCase),
            "Ожидается «Заказ: товар 2 шт»"
        );
        var result = new Dictionary<long, ItemInput>();
        var body = Regex.Replace(input![(input.IndexOf(':') + 1)..], @"(?<=\d),(?=\d)", ".");
        foreach (
            var raw in body.Split(
                [',', ';', '\n', '\r'],
                StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries
            )
        )
        {
            var m = Position.Match(Normalize(raw));
            if (!m.Success || !names.TryGetValue(m.Groups["name"].Value, out var id) || id <= 0)
                throw new RuleError("Уточните товар и количество: " + raw);
            var unit = m.Groups["unit"].Value;
            var kg = unit.StartsWith('к');
            var byWeight = kg || unit.StartsWith('г');
            var number = m.Groups["n"].Value;
            var amount = decimal.Parse(number, CultureInfo.InvariantCulture) * (kg ? 1000 : 1);
            Check((kg || !number.Contains('.')) && amount > 0, "Укажите целые штуки или граммы");
            var previous = result.GetValueOrDefault(id);
            var grams = (previous?.WeightGrams ?? 0) + (byWeight ? amount : 0);
            var pieces = (previous?.Quantity ?? 0) + (byWeight ? 0 : amount);
            Check(grams <= 100000000 && pieces <= 100000, "Слишком большое количество");
            result[id] = new(id, (int)pieces, (int)grams);
        }
        Check(result.Count > 0, "Заказ пуст");
        return result;
    }
}
