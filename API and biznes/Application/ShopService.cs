global using Microsoft.EntityFrameworkCore;
global using static Shop.Rules;

namespace Shop;

public interface IStore
{
    DbSet<T> Set<T>()
        where T : class;
    Task<int> SaveChangesAsync(CancellationToken ct);
}

public record Settings(
    long? ChatId,
    TimeZoneInfo Zone,
    DeliveryTerms Delivery,
    bool NotifyProduction = false,
    bool NotifyDelivered = false
);

public sealed partial class ShopService(IStore db, IOrderTextParser parser, Settings settings)
{
    DbSet<T> Table<T>()
        where T : Row => db.Set<T>();

    async Task<T> Get<T>(long id, CancellationToken ct)
        where T : Row =>
        await Table<T>().FindAsync([id], ct) ?? throw new RuleError("Запись не найдена", 404);

    async Task<T> Save<T>(T row, CancellationToken ct)
        where T : Row
    {
        if (row.Id == 0)
            Table<T>().Add(row);
        // Маркер версии из ответа на запись должен совпадать с микросекундами PostgreSQL.
        var now = DateTimeOffset.UtcNow;
        var stamp = now.AddTicks(-(now.Ticks % TimeSpan.TicksPerMicrosecond));
        row.UpdatedAt =
            row.Id != 0 && stamp <= row.UpdatedAt
                ? row.UpdatedAt.AddTicks(TimeSpan.TicksPerMicrosecond)
                : stamp;
        await db.SaveChangesAsync(ct);
        return row;
    }

    void Log(Row row, string action, string? reason = null) =>
        Table<History>()
            .Add(
                new()
                {
                    Entity = row.GetType().Name,
                    EntityId = row.Id,
                    Action = action,
                    Reason = reason,
                }
            );

    void Notify(string kind, long? target, object data)
    {
        if (target.HasValue)
            Table<Notice>()
                .Add(
                    new()
                    {
                        Kind = kind,
                        Target = target.Value,
                        Payload = System.Text.Json.JsonSerializer.Serialize(
                            data,
                            System.Text.Json.JsonSerializerOptions.Web
                        ),
                    }
                );
    }
}
