using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace Shop;

public sealed class Factory : IDesignTimeDbContextFactory<ShopDb>
{
    public ShopDb CreateDbContext(string[] args) =>
        new(
            new DbContextOptionsBuilder<ShopDb>()
                .UseNpgsql(
                    Environment.GetEnvironmentVariable("ConnectionStrings__Shop")
                        ?? "Host=localhost;Database=shop"
                )
                .Options
        );
}
