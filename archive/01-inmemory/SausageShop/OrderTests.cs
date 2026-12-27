using SausageShop.Domain.Data;
using SausageShop.Domain.Entities;
using SausageShop.Tests.Fixtures;
using System.Linq;
using Xunit;


namespace SausageShop.Tests;

/// <summary>
/// Содержит тесты запросов к заказам магазина.
/// </summary>
public class QueriesTests(ShopFixture fixture) : IClassFixture<ShopFixture>
{
    /// <summary>
    /// Проверяет, что отбор по покупателю возвращает номера его заказов.
    /// </summary>
    [Fact]
    public void GetOrdersForCustomer_WithExistingCustomer_ReturnsMatchingOrderIds()
    {
        var context = fixture.Context;
        const int customerId = 1;
        int[] expectedOrderIds = { 101, 102 };
        int[] actualOrderIds = context.Orders
           .Where(order => order.CustomerId == customerId)
           .Select(order => order.Id)
           .OrderBy(id => id)
           .ToArray();
        Assert.Equal(expectedOrderIds, actualOrderIds);
    }

    /// <summary>
    /// Проверяет, что для неизвестного покупателя результат пуст.
    /// </summary>
    [Fact]

    public void GetOrdersForCustomer_WithUnknownCustomer_ReturnsEmptyResult()
    {
        var context = fixture.Context;
        const int customerId = 999;

        var actualOrders = context.Orders
            .Where(order => order.CustomerId == customerId);
        Assert.Empty(actualOrders);

    }

    /// <summary>
    /// Проверяет порядок заказов от самого тяжёлого к самому лёгкому.
    /// </summary>
    [Fact]
    public void GetOrdersByWeight_ReturnsOrderIdsFromHeaviestToLightest()
    {
        var context = fixture.Context;
        int[] expectedOrderIds = { 103, 101, 102 };

        var actualOrders = context.Orders
            .OrderByDescending(order => order.WeighKg)
            .Select(order => order.Id)
            .ToArray();
        Assert.Equal(expectedOrderIds,actualOrders);

    }

    /// <summary>
    /// Проверяет суммарный вес заказанного товара.
    /// </summary>
    [Fact]
    public void GetTotalWeightForSausage_WithExistingProduct_ReturnsSumOfOrderWeights()
    {
        var context = fixture.Context;
        const int sausageId = 10;
        const decimal expectedWeightKg = 3.5m;

        decimal actualWeightKg = context.Orders
            .Where(order => order.SausageId == sausageId)
            .Sum(order => order.WeighKg);

        Assert.Equal(expectedWeightKg, actualWeightKg);
    }

    /// <summary>
    /// Проверяет, что результат содержит уникальные номера покупателей товара.
    /// </summary>
    [Fact]
    public void GetBuyersForSausage_ReturnsUniqueCustomerIds()
    {
        var context = DataSeeder.Seed();
        const int sausageId = 10;
        int[] expectedCustomerIds = { 1, 2 };

        var firstOrder = context.Orders.Single(order => order.Id == 101);

        context.Orders.Add(new Order
        {
            Id = 104,
            Customer = firstOrder.Customer,
            Sausage = firstOrder.Sausage,
            WeighKg = 1m
        });

        int[] actualCustomerIds = context.Orders
            .Where(order => order.SausageId == sausageId)
            .Select(order => order.CustomerId)
            .Distinct()
            .OrderBy(id => id)
            .ToArray();

        Assert.Equal(expectedCustomerIds, actualCustomerIds);
    }
}