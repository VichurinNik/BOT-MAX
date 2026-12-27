using Microsoft.AspNetCore.Authentication.BearerToken;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;

namespace Shop;

public static class Auth
{
    public static async Task Initialize(WebApplication app)
    {
        using var scope = app.Services.CreateScope();
        var cfg = app.Configuration;
        if (cfg.GetValue<bool>("Migrate"))
            await scope.ServiceProvider.GetRequiredService<ShopDb>().Database.MigrateAsync();
        if (cfg["Owner:Password"] is not { Length: > 0 } password)
            return;
        var users = scope.ServiceProvider.GetRequiredService<UserManager<IdentityUser>>();
        if (await users.FindByNameAsync("owner") != null)
            return;
        var r = await users.CreateAsync(new IdentityUser("owner"), password);
        if (!r.Succeeded)
            throw new InvalidOperationException(string.Join(", ", r.Errors.Select(e => e.Code)));
    }

    public static void Map(RouteGroupBuilder api)
    {
        var scheme = IdentityConstants.BearerScheme;
        api.MapPost(
                "/auth/login",
                async Task<IResult> (
                    Login input,
                    SignInManager<IdentityUser> manager,
                    ShopDb db,
                    IConfiguration cfg,
                    CancellationToken ct
                ) =>
                {
                    if (string.IsNullOrEmpty(input.Password) || input.UserName != "owner")
                        return Results.Unauthorized();
                    var user = await manager.UserManager.FindByNameAsync("owner");
                    if (
                        user == null
                        || !(await OwnerSecurity.Verify(input, manager, user, db, cfg, ct))
                    )
                        return Results.Unauthorized();
                    return Results.SignIn(
                        await manager.CreateUserPrincipalAsync(user),
                        authenticationScheme: scheme
                    );
                }
            )
            .AllowAnonymous();
        api.MapPost(
                "/auth/refresh",
                async Task<IResult> (
                    Refresh input,
                    SignInManager<IdentityUser> manager,
                    IOptionsMonitor<BearerTokenOptions> options
                ) =>
                {
                    if (input.RefreshToken is not { Length: > 0 and <= 16384 })
                        return Results.Unauthorized();
                    var ticket = options
                        .Get(scheme)
                        .RefreshTokenProtector.Unprotect(input.RefreshToken ?? "");
                    if (
                        ticket?.Properties.ExpiresUtc is not { } expires
                        || expires <= DateTimeOffset.UtcNow
                        || await manager.ValidateSecurityStampAsync(ticket.Principal)
                            is not { UserName: "owner" } user
                    )
                        return Results.Unauthorized();
                    return Results.SignIn(
                        await manager.CreateUserPrincipalAsync(user),
                        authenticationScheme: scheme
                    );
                }
            )
            .AllowAnonymous();
        api.MapPost(
            "/auth/logout",
            async Task<IResult> (HttpContext ctx, UserManager<IdentityUser> users) =>
            {
                var user = await users.GetUserAsync(ctx.User);
                if (user == null || !(await users.UpdateSecurityStampAsync(user)).Succeeded)
                    return Results.Conflict();
                return Results.Ok(new { loggedOut = true });
            }
        );
        api.MapGet("/auth/me", (HttpContext c) => new { userName = c.User.Identity!.Name });
    }
}
