using SausageShop.Domain.Entities;

namespace SausageShop.Domain.Repositories;


public interface IOrderRepository
{
    IReadOnlyList<Order> GetAll();
}