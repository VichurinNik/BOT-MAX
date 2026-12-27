
namespace SausageShop.Domain.Entities;
/// <summary>
/// Представляет покупателя магазина.
/// </summary>
public class Customer
{
    /// <summary>
    /// Идентификатор покупателя.
    /// </summary>
    public int Id { get; set; }
    /// <summary>
    /// Полное имя покупателя.
    /// </summary>
    public required string FullName { get; set; }
    /// <summary>
    /// Номер телефона покупателя.
    /// </summary>
    public required string Phone {  get; set; }
    /// <summary>
    /// Адрес покупателя.
    /// </summary>
    public required string Adres {  get; set; }
    /// <summary>
    /// Список заказов покупателя.
    /// </summary>
    public List<Order> Orders { get; set; } = [] ;
}

