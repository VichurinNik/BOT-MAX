using SausageShop.Domain.Entities;

namespace SausageShop.Domain.Data;

/// <summary>
/// Создаёт начальные данные магазина.
/// </summary>
public static class DataSeeder
{
    /// <summary>
    /// Создаёт новый контекст и заполняет его покупателями, товарами и заказами.
    /// </summary>
    public static ShopContext Seed()
    {
        var context = new ShopContext();

        var firstCustomer = new Customer
        {
            Id = 1,
            FullName = "Анна Иванова",
            Phone = "+70000000001",
            Adres = "Тестовый адрес 1"
        };

        var secondCustomer = new Customer
        {
            Id = 2,
            FullName = "Иван Петров",
            Phone = "+70000000002",
            Adres = "Тестовый адрес 2"
        };

        context.Customers.Add(firstCustomer);
        context.Customers.Add(secondCustomer);

        var doktorskaya = new Sausage
        {
            Id = 10,
            Name = "Докторская",
            PricePerKg = 600m
        };

        var lyubitelskaya = new Sausage
        {
            Id = 20,
            Name = "Любительская",
            PricePerKg = 800m
        };

        context.Sausages.Add(doktorskaya);
        context.Sausages.Add(lyubitelskaya);

        var firstOrder = new Order
        {
            Id = 101,
            WeighKg = 1.5m,
            Customer = firstCustomer,
            Sausage = doktorskaya
        };

        var secondOrder = new Order
        {
            Id = 102,
            WeighKg = 0.5m,
            Customer = firstCustomer,
            Sausage = lyubitelskaya
        };

        var thirdOrder = new Order
        {
            Id = 103,
            WeighKg = 2m,
            Customer = secondCustomer,
            Sausage = doktorskaya
        };

        context.Orders.Add(firstOrder);
        context.Orders.Add(secondOrder);
        context.Orders.Add(thirdOrder);

        firstCustomer.Orders.Add(firstOrder);
        firstCustomer.Orders.Add(secondOrder);
        secondCustomer.Orders.Add(thirdOrder);

        return context;
    }
}