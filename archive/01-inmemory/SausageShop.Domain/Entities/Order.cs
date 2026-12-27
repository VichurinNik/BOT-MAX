namespace SausageShop.Domain.Entities;

/// <summary>
/// Представляет заказ на один товар.
/// </summary>
public class Order
{
    /// <summary>
    /// Идентификатор заказа.
    /// </summary>
    public int Id { get; set; }

    /// <summary>
    /// Вес товара в заказе в килограммах.
    /// </summary>
    public decimal WeighKg { get; set; }

    /// <summary>
    /// Покупатель, оформивший заказ.
    /// </summary>
    public required Customer Customer { get; set; }

    /// <summary>
    /// Идентификатор связанного покупателя.
    /// </summary>
    public int CustomerId => Customer.Id;

    /// <summary>
    /// Товар, указанный в заказе.
    /// </summary>
    public required Sausage Sausage { get; set; }

    /// <summary>
    /// Идентификатор связанного товара.
    /// </summary>
    public int SausageId => Sausage.Id;
}
