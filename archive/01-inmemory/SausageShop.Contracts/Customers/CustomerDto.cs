namespace SausageShop.Contracts.Customers;

public class CustomerDto
{
    public int Id { get; set; }
    public required string FullName { get; set; }
}