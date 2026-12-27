using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Npgsql;
using Shop;

if (args is ["--probe"])
{
    using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
    using var response = await client.GetAsync("http://127.0.0.1:8080/health/ready");
    Environment.ExitCode = response.IsSuccessStatusCode ? 0 : 1;
    return;
}
var builder = WebApplication.CreateBuilder(args);
SecureHost.Configure(builder);
var cfg = builder.Configuration;
var services = builder.Services;

// Локальный Compose запущен в одном экземпляре. Ключи остаются в памяти до перезапуска.
if (cfg.GetValue<bool>("EphemeralKeys"))
    services.AddDataProtection().UseEphemeralDataProtectionProvider();
builder.WebHost.ConfigureKestrel(k =>
{
    k.AddServerHeader = false;
    k.Limits.MaxRequestBodySize = 131072;
});
if (
    cfg["Bot:Key"] is { Length: > 0 } key
    && (key.Trim().Length < 32 || key == cfg["Owner:Password"])
)
    throw new InvalidOperationException("Для бота нужен отдельный ключ не короче 32 символов");
services.AddDbContext<ShopDb>(o => o.UseNpgsql(DatabaseSetup.Connection(cfg)));
services.AddScoped<IStore>(s => s.GetRequiredService<ShopDb>());
services.AddScoped<ShopService>();
services.AddSingleton<IOrderTextParser, OrderTextParser>();
services.AddSingleton(
    new Settings(
        cfg.GetValue<long?>("Bot:ChatId"),
        TimeZoneInfo.FindSystemTimeZoneById(cfg["BusinessZone"] ?? "Europe/Moscow"),
        cfg.GetSection("Delivery").Get<DeliveryTerms>()
            ?? throw new InvalidOperationException("Не заданы условия доставки"),
        cfg.GetValue<bool>("Bot:NotifyProduction"),
        cfg.GetValue<bool>("Bot:NotifyDelivered")
    )
);
services
    .AddIdentityCore<IdentityUser>(o => o.Password.RequiredLength = 12)
    .AddEntityFrameworkStores<ShopDb>()
    .AddSignInManager()
    .AddDefaultTokenProviders();
services
    .AddAuthentication(IdentityConstants.BearerScheme)
    .AddBearerToken(IdentityConstants.BearerScheme, o =>
    {
        o.BearerTokenExpiration = TimeSpan.FromMinutes(15);
        o.RefreshTokenExpiration = TimeSpan.FromDays(7);
    })
    .AddScheme<AuthenticationSchemeOptions, BotAuthentication>(BotAuthentication.SchemeName, _ =>
    { });
var ownerPolicy = new AuthorizationPolicyBuilder()
    .RequireAuthenticatedUser()
    .RequireUserName("owner")
    .Build();
services
    .AddAuthorizationBuilder()
    .SetFallbackPolicy(ownerPolicy)
    .SetDefaultPolicy(ownerPolicy)
    .AddPolicy("BotOnly", p =>
        p.AddAuthenticationSchemes(BotAuthentication.SchemeName).RequireAuthenticatedUser()
    );
services.AddOpenApi();
services.AddProblemDetails();
services.ConfigureHttpJsonOptions(o =>
    o.SerializerOptions.Converters.Add(new JsonStringEnumConverter(null, false))
);
services.AddCors(o =>
    o.AddDefaultPolicy(p =>
    {
        if (cfg["OwnerOrigin"] is { Length: > 0 } origin)
        {
            if (
                !Uri.TryCreate(origin, UriKind.Absolute, out var uri)
                || origin != uri.GetLeftPart(UriPartial.Authority)
                || (uri.Scheme != "https" && !(uri.IsLoopback && uri.Scheme == "http"))
            )
                throw new InvalidOperationException("Укажите один HTTPS origin владельца");
            p.WithOrigins(origin)
                .WithHeaders("Authorization", "Content-Type")
                .WithMethods("GET", "POST", "PUT", "DELETE");
        }
    })
);
services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = 429;
    o.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(c =>
    {
        var login = c.Request.Path.StartsWithSegments("/api/v1/auth/login");
        return RateLimitPartition.GetFixedWindowLimiter(
            $"{login}:{c.Connection.RemoteIpAddress}",
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = login ? 10 : 600,
                Window = TimeSpan.FromMinutes(1),
            }
        );
    });
});
var app = builder.Build();
if (args is ["--recover-owner"])
{
    await OwnerSecurity.Recover(app);
    return;
}
if (args is ["--prepare-db"])
{
    await DatabaseSetup.Prepare(app);
    return;
}
await Auth.Initialize(app);
app.UseExceptionHandler(a => a.Run(c => Results.Problem("Ошибка сервера").ExecuteAsync(c)));
app.Use(
    async (context, next) =>
    {
        context.Response.OnStarting(() =>
        {
            context.Response.Headers.CacheControl = "no-store";
            context.Response.Headers.XContentTypeOptions = "nosniff";
            context.Response.Headers["Referrer-Policy"] = "no-referrer";
            return Task.CompletedTask;
        });
        await next();
    }
);
SecureHost.Monitor(app);
app.UseStatusCodePages();
app.UseCors();
app.UseRateLimiter();
app.UseAuthentication();
app.Use(
    async (c, next) =>
    {
        if (
            c.User.Identity?.IsAuthenticated == true
            && await c
                .RequestServices.GetRequiredService<SignInManager<IdentityUser>>()
                .ValidateSecurityStampAsync(c.User) == null
        )
        {
            c.Response.StatusCode = 401;
            return;
        }
        try
        {
            await next();
        }
        catch (RuleError e)
        {
            await Results.Problem(e.Message, statusCode: e.StatusCode).ExecuteAsync(c);
        }
        catch (DbUpdateException e)
            when (e.InnerException is PostgresException { SqlState: "23505" or "23503" })
        {
            await Results.Problem("Конфликт данных", statusCode: 409).ExecuteAsync(c);
        }
    }
);
app.UseAuthorization();
app.MapGet("/health", () => Results.Ok(new { status = "ok" })).AllowAnonymous();
app.MapGet("/health/ready", async (ShopDb db, CancellationToken ct) =>
        await db.Database.CanConnectAsync(ct)
        && !(await db.Database.GetPendingMigrationsAsync(ct)).Any()
            ? Results.Ok()
            : Results.StatusCode(503)
    )
    .AllowAnonymous();
app.MapOpenApi().RequireAuthorization();
var api = app.MapGroup("/api/v1").RequireAuthorization();
Auth.Map(api);
api.AddEndpointFilter(Atomic);
var bot = app.MapGroup("/internal/v1/max")
    .RequireAuthorization("BotOnly")
    .AddEndpointFilter(Atomic);
Routes.Map(api, bot);
app.Run();

/// <summary>Одна запись за раз для небольшого цеха. Блокировка общая для всех экземпляров API.</summary>
static async ValueTask<object?> Atomic(
    EndpointFilterInvocationContext context,
    EndpointFilterDelegate next
)
{
    var c = context.HttpContext;
    if (HttpMethods.IsGet(c.Request.Method) || c.Request.Path.StartsWithSegments("/api/v1/auth"))
        return await next(context);
    var db = c.RequestServices.GetRequiredService<ShopDb>();
    var ct = c.RequestAborted;
    await using var tx = await db.Database.BeginTransactionAsync(ct);
    await db.Database.ExecuteSqlRawAsync("SELECT pg_advisory_xact_lock(52493471)", ct);
    var result = await next(context);
    await db.SaveChangesAsync(ct);
    await tx.CommitAsync(ct);
    return result;
}

public partial class Program { }
