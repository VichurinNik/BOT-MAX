using System.Text.Json;
using System.Text.RegularExpressions;

namespace Shop;

public sealed partial class ShopService
{
    // Одна незаконченная анкета на аккаунт. Контакты не включаем в Receipt и Notice.
    sealed class ContactForm
    {
        public long OrderId { get; set; }
        public Guid OrderAction { get; set; }
        public Status InitialStatus { get; set; }
        public DateTimeOffset Started { get; set; } = DateTimeOffset.UtcNow;
        public Guid Token { get; set; } = Guid.NewGuid();
        public string Step { get; set; } = "first";
        public string? First { get; set; }
        public string? Last { get; set; }
        public string? Phone { get; set; }
        public string? Address { get; set; }
    }

    static ContactForm? CurrentForm(Customer c) =>
        c.ContactFormJson is string json ? JsonSerializer.Deserialize<ContactForm>(json) : null;

    static void BeginContact(Customer c, Order o)
    {
        var f = new ContactForm
        {
            OrderId = o.Id,
            OrderAction = o.ConfirmAction,
            InitialStatus = o.Status,
            First = o.RecipientFirstName ?? c.FirstName,
            Last = o.RecipientLastName ?? c.LastName,
            Phone = o.RecipientPhone ?? c.PhoneNumber,
            Address = o.DeliveryAddress ?? c.DeliveryAddress,
        };
        if (ValidName(f.First) && ValidName(f.Last))
            f.Step = "nameCheck";
        c.ContactFormJson = JsonSerializer.Serialize(f);
    }

    static bool ValidName(string? value) =>
        value is { Length: > 0 and <= 60 }
        && Regex.IsMatch(value, @"\A\p{L}+(?:[ '’‑-]\p{L}+)*\z", RegexOptions.NonBacktracking);

    static string? Phone(string? raw)
    {
        if (raw is null || raw.Length > 40 || !Regex.IsMatch(raw, @"\A\+?[0-9() -]+\z"))
            return null;
        var digits = new string(raw.Where(char.IsAsciiDigit).ToArray());
        if (!raw.StartsWith('+'))
        {
            if (digits.Length == 10)
                digits = "7" + digits;
            if (digits.Length != 11 || digits[0] is not ('7' or '8'))
                return null;
            digits = "7" + digits[1..];
        }
        if (
            digits.Length is < 8 or > 15
            || digits[0] == '0'
            || (digits[0] == '7' && digits.Length != 11)
        )
            return null;
        return "+" + digits;
    }

    static bool ValidAddress(string? value) =>
        value is { Length: >= 5 and <= 300 }
        && value.Any(char.IsLetter)
        && !value.Any(char.IsControl);

    static object FormView(ContactForm? f, string? error = null)
    {
        if (f == null)
            return new { step = "none" };
        return new
        {
            f.OrderId,
            f.Step,
            f.Token,
            error,
            confirming = f.InitialStatus == Status.Draft,
            first = f.First,
            last = f.Last,
            phone = f.Phone,
            address = f.Address,
        };
    }

    public async Task<object> Contact(ContactInput d, CancellationToken ct)
    {
        Check(d.UserId > 0 && d.ChatId == d.UserId, "Только в личной переписке", 403);
        var c = await Table<Customer>()
            .SingleOrDefaultAsync(x => x.MaxUserId == d.UserId && x.IsActive, ct);
        if (c == null)
            return FormView(null);
        var key = $"contact:{d.UserId}:{Text(d.EventId)}";
        var f = CurrentForm(c);
        if (f != null && f.Started < DateTimeOffset.UtcNow.AddMinutes(-30))
        {
            c.ContactFormJson = null;
            f = null;
        }
        if (d.Action == "state")
            return FormView(f);
        var prior = await Table<Receipt>().SingleOrDefaultAsync(x => x.Key == key, ct);
        if (prior != null)
            return prior.Result == "saved" ? new { step = "saved" } : FormView(f);
        void Seen(string value = "ok") =>
            Table<Receipt>()
                .Add(
                    new Receipt
                    {
                        UserId = d.UserId,
                        Key = key,
                        Result = value,
                    }
                );
        if (d.Action == "start")
        {
            var target = await Table<Order>()
                .SingleOrDefaultAsync(
                    x =>
                        x.Id == d.OrderId
                        && x.CustomerId == c.Id
                        && (x.Status == Status.Confirmed || x.Status == Status.PendingReview),
                    ct
                )
                ?? throw new RuleError("Заказ недоступен", 403);
            Accepting(await Read<Pool>(target.PoolId, ct));
            BeginContact(c, target);
            Seen();
            return FormView(CurrentForm(c));
        }
        if (f == null)
            return FormView(null);
        if (d.Action != "input" && d.Action != "stop")
            Check(d.Token == f.Token, "Кнопка устарела", 409);
        if (d.Action == "stop" || d.Action == "abort")
        {
            c.ContactFormJson = null;
            Seen();
            return FormView(null);
        }
        var order = await Table<Order>()
            .SingleOrDefaultAsync(x => x.Id == f.OrderId && x.CustomerId == c.Id, ct);
        if (
            order == null
            || order.Status != f.InitialStatus
            || order.ConfirmAction != f.OrderAction
        )
        {
            c.ContactFormJson = null;
            return FormView(null);
        }
        Accepting(await Read<Pool>(order.PoolId, ct));
        var input = d.Value?.Trim();
        if (d.Action == "input" && d.Timestamp is { } sent && sent < f.Started.AddSeconds(-2))
            return FormView(f);
        string AfterName() => Phone(f.Phone) != null ? "phoneCheck" : "phone";
        string AfterPhone() => ValidAddress(f.Address) ? "addressCheck" : "address";
        if (d.Action == "input")
            Seen();
        switch (d.Action, f.Step)
        {
            case ("input", "first"):
                if (!ValidName(input))
                    return FormView(f, "name");
                f.First = input;
                f.Step = "last";
                break;
            case ("input", "last"):
                if (!ValidName(input))
                    return FormView(f, "name");
                f.Last = input;
                f.Step = AfterName();
                break;
            case ("yes", "nameCheck"):
                f.Step = AfterName();
                break;
            case ("yes", "phoneCheck"):
                f.Step = AfterPhone();
                break;
            case ("yes", "addressCheck"):
                f.Step = "review";
                break;
            case ("input", "phone"):
                if (Phone(input) is not string phone)
                    return FormView(f, "phone");
                f.Phone = phone;
                f.Step = AfterPhone();
                break;
            case ("input", "address"):
                if (!ValidAddress(input))
                    return FormView(f, "address");
                f.Address = input;
                f.Step = "review";
                break;
            case ("name", "nameCheck" or "review"):
                f.Step = "first";
                break;
            case ("phone", "phoneCheck" or "review"):
                f.Step = "phone";
                break;
            case ("address", "addressCheck" or "review"):
                f.Step = "address";
                break;
            case ("save", "review"):
                Check(
                    ValidName(f.First)
                        && ValidName(f.Last)
                        && Phone(f.Phone) != null
                        && ValidAddress(f.Address)
                );
                c.FirstName = order.RecipientFirstName = f.First;
                c.LastName = order.RecipientLastName = f.Last;
                c.DisplayName = $"{f.First} {f.Last}";
                c.PhoneNumber = order.RecipientPhone = Phone(f.Phone);
                if (order.DeliveryAddress != f.Address)
                {
                    order.DeliveryCity = null;
                    order.DistanceKm = order.QuotedDeliveryFee = order.DeliveryFee = null;
                }
                c.DeliveryAddress = order.DeliveryAddress = f.Address;
                c.ContactFormJson = null;
                c.UpdatedAt = DateTimeOffset.UtcNow;
                Log(order, "DeliveryContactSaved");
                if (order.Status == Status.Draft)
                    await ChangeOrder(order.Id, Status.PendingReview, null, ct, false);
                else
                {
                    SubmitForReview(order);
                    await Save(order, ct);
                }
                Notify(
                    "order.reply",
                    d.UserId,
                    new
                    {
                        d.UserId,
                        response = new { orderId = order.Id, status = order.Status.ToString() },
                    }
                );
                Seen("saved");
                return new { step = "saved", orderId = order.Id };
            case ("input", _):
                return FormView(f);
            default:
                throw new RuleError("Кнопка устарела", 409);
        }
        f.Token = Guid.NewGuid();
        c.ContactFormJson = JsonSerializer.Serialize(f);
        if (d.Action != "input")
            Seen();
        return FormView(f);
    }
}
