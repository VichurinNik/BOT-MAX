using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Encodings.Web;
using Microsoft.AspNetCore.Authentication;
using Microsoft.Extensions.Options;

namespace Shop;

/// <summary>Служебное удостоверение бота действительно только для маршрутов MAX.</summary>
public sealed class BotAuthentication(
    IOptionsMonitor<AuthenticationSchemeOptions> options,
    ILoggerFactory logger,
    UrlEncoder encoder,
    IConfiguration config
) : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    public const string SchemeName = "MaxService";

    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        var key = config["Bot:Key"];
        var supplied = Request.Headers["X-Bot-Key"];
        if (
            key is not { Length: >= 32 }
            || supplied.Count != 1
            || !CryptographicOperations.FixedTimeEquals(
                Encoding.UTF8.GetBytes(key),
                Encoding.UTF8.GetBytes(supplied[0] ?? "")
            )
        )
            return Task.FromResult(AuthenticateResult.NoResult());

        var identity = new ClaimsIdentity([new Claim(ClaimTypes.Name, "max")], SchemeName);
        var ticket = new AuthenticationTicket(new ClaimsPrincipal(identity), SchemeName);
        return Task.FromResult(AuthenticateResult.Success(ticket));
    }
}
