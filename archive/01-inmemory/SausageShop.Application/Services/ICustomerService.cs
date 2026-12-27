using SausageShop.Contracts.Customers;

namespace SausageShop.Application.Services;

public interface ICustomerService
{
    IReadOnlyList<CustomerDto> GetAll();
}