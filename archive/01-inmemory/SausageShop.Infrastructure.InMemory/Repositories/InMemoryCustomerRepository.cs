using SausageShop.Domain.Data;
using SausageShop.Domain.Entities;
using SausageShop.Domain.Repositories;

namespace SausageShop.Infrastructure.InMemory.Repositories;

public class InMemoryCustomerRepository : ICustomerRepository
{
    private readonly ShopContext _context;

    public InMemoryCustomerRepository(ShopContext context)
    {
        _context = context;
    }

    public IReadOnlyList<Customer> GetAll()
    {
        return _context.Customers;
    }
}