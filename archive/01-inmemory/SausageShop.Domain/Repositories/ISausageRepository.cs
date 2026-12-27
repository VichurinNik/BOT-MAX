using SausageShop.Domain.Entities;

namespace SausageShop.Domain.Repositories;

public interface ISausageRepository
{
    IReadOnlyList<Sausage> GetAll();
}