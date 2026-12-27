namespace SausageShop.Domain.Entities;

/// <summary>
/// Представляет вид колбасы в ассортименте магазина.
/// </summary>
public class Sausage
{
    /// <summary>
    /// Идентификатор товара.
    /// </summary>
    public int Id { get; set; }

    /// <summary>
    /// Название товара.
    /// </summary>
    public string Name { get; set; }

    /// <summary>
    /// Цена за килограмм товара.
    /// </summary>
    public decimal PricePerKg { get; set; }
}
