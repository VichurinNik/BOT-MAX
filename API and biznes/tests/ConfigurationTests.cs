using Microsoft.Extensions.Configuration;
using Npgsql;
using Xunit;

namespace Shop;

public class ConfigurationTests
{
    [Fact]
    public void MissingConnectionFailsClosed()
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection().Build();
        Assert.Throws<InvalidOperationException>(() => DatabaseSetup.Connection(config));
    }

    [Fact]
    public void PasswordCharactersArePreserved()
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection().Build();
        config["ConnectionStrings:Shop"] =
            "Host=sausage-postgres;Database=sausage;Username=shop_api";
        config["DatabasePassword"] = Guid.NewGuid().ToString("N") + "; ='";
        var cs = new NpgsqlConnectionStringBuilder(DatabaseSetup.Connection(config));
        Assert.Equal(config["DatabasePassword"], cs.Password);
        Assert.Equal("shop_api", cs.Username);
        Assert.Equal("sausage-postgres", cs.Host);
    }
}
