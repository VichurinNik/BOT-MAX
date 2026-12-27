using SausageShop.Domain.Data;

namespace SausageShop.Tests.Fixtures;

/// <summary>
/// Подготавливает данные магазина для тестов.
/// </summary>
public class ShopFixture
{
    /// <summary>
    /// Контекст магазина с начальными данными.
    /// </summary>
    public ShopContext Context { get; }

    /// <summary>
    /// Создаёт фикстуру и заполняет контекст магазина.
    /// </summary>
    public ShopFixture()
    {
        Context = DataSeeder.Seed();
    }
}
