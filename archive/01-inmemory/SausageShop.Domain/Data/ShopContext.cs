using System.Collections.Generic;
using SausageShop.Domain.Entities;

namespace SausageShop.Domain.Data;

/// <summary>
/// Хранит данные магазина в памяти.
/// </summary>
public class ShopContext
{
    /// <summary>
    /// Все покупатели магазина.
    /// </summary>
    public List<Customer> Customers { get; } = [];
    /// <summary>
    /// Все товары магазина.
    /// </summary>
    public List<Sausage> Sausages { get; } = [];
    /// <summary>
    /// Все заказы магазина.
    /// </summary>
    public List<Order> Orders { get; } = [];
}