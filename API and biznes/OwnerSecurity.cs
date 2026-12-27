using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using OtpNet;

namespace Shop;

public static class OwnerSecurity
{
    // Проверка и запись принятого интервала синхронизированы между процессами.
    public static async Task<bool> Verify(
        Login input,
        SignInManager<IdentityUser> manager,
        IdentityUser user,
        ShopDb db,
        IConfiguration cfg,
        CancellationToken ct
    )
    {
        if (!cfg.GetValue<bool>("RequireMfa"))
            return (await manager.CheckPasswordSignInAsync(user, input.Password, true)).Succeeded;
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await db.Database.ExecuteSqlRawAsync("SELECT pg_advisory_xact_lock(52493472)", ct);
        await db.Entry(user).ReloadAsync(ct);
        var users = manager.UserManager;
        if (await users.IsLockedOutAsync(user))
            return false;
        if (!await users.CheckPasswordAsync(user, input.Password))
        {
            await users.AccessFailedAsync(user);
            await tx.CommitAsync(ct);
            return false;
        }
        var code = input.Code;
        var totp = new Totp(Base32Encoding.ToBytes(cfg["Owner:Totp"]!));
        var last = await users.GetAuthenticationTokenAsync(user, "Shop", "LastTotp");
        if (
            code is not { Length: 6 }
            || !code.All(char.IsAsciiDigit)
            || !totp.VerifyTotp(code, out var step, new VerificationWindow(previous: 1, future: 1))
            || (long.TryParse(last, out var used) && step <= used)
        )
        {
            await users.AccessFailedAsync(user);
            await tx.CommitAsync(ct);
            return false;
        }
        if (
            !(
                await users.SetAuthenticationTokenAsync(user, "Shop", "LastTotp", step.ToString())
            ).Succeeded || !(await users.ResetAccessFailedCountAsync(user)).Succeeded
        )
            return false;
        await tx.CommitAsync(ct);
        return true;
    }

    /// <summary>Только локальная консоль администратора. Пароль не передаётся в аргументах процесса.</summary>
    public static async Task Recover(WebApplication app)
    {
        if (!Console.IsInputRedirected || app.Configuration["AdminJob"] != "true")
            throw new InvalidOperationException(
                "Восстановление доступно только в задаче администратора со стандартным вводом"
            );
        using var scope = app.Services.CreateScope();
        var users = scope.ServiceProvider.GetRequiredService<UserManager<IdentityUser>>();
        var db = scope.ServiceProvider.GetRequiredService<ShopDb>();
        await using var tx = await db.Database.BeginTransactionAsync();
        var user = await users.FindByNameAsync("owner")
            ?? throw new InvalidOperationException("Нет владельца");
        var pass = await Console.In.ReadLineAsync();
        if (
            string.IsNullOrEmpty(pass)
            || pass == app.Configuration["DatabasePassword"]
            || pass == app.Configuration["RuntimePassword"]
            || !(
                await users.ResetPasswordAsync(
                    user,
                    await users.GeneratePasswordResetTokenAsync(user),
                    pass
                )
            ).Succeeded
            || !(await users.SetLockoutEndDateAsync(user, null)).Succeeded
            || !(await users.ResetAccessFailedCountAsync(user)).Succeeded
            || !(await users.UpdateSecurityStampAsync(user)).Succeeded
        )
            throw new InvalidOperationException(
                "Пароль не изменён. Проверьте требования Identity."
            );
        await tx.CommitAsync();
        Console.WriteLine("Пароль обновлён, старые сеансы отозваны. Второй фактор сохранён.");
    }
}
