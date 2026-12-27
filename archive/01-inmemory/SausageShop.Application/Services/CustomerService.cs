using System.Linq;
using SausageShop.Contracts.Customers;
using SausageShop.Domain.Repositories;

namespace SausageShop.Application.Services;

public class CustomerService : ICustomerService
{
    private readonly ICustomerRepository _repository;

    public CustomerService(ICustomerRepository repository)
    {
        _repository = repository;
    }

    public IReadOnlyList<CustomerDto> GetAll()
    {
        return _repository.GetAll()
            .Select(customer => new CustomerDto
            {
                Id = customer.Id,
                FullName = customer.FullName
            })
            .ToList();
    }
}