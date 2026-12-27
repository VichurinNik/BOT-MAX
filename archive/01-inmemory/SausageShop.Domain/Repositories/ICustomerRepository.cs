using SausageShop.Domain.Entities;

namespace SausageShop.Domain.Repositories;

public interface ICustomerRepository
{
    IReadOnlyList<Customer> GetAll();
}