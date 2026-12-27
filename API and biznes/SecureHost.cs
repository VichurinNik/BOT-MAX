using System.Security.Cryptography.X509Certificates;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;

namespace Shop;

public static class SecureHost
{
    public static void Configure(WebApplicationBuilder builder)
    {
        var cfg = builder.Configuration;
        if (!cfg.GetValue<bool>("SecureMode"))
            return;
        string Read(string name) => File.ReadAllText("/run/secrets/" + name).TrimEnd('\r', '\n');
        if (cfg["AdminJob"] == "true")
        {
            cfg["DatabasePassword"] = Read("postgres");
            cfg["RuntimePassword"] = Read("runtime");
            cfg["BackupPassword"] = Read("backup");
            cfg["Owner:Password"] = Read("owner");
            return;
        }
        cfg["DatabasePassword"] = Read("runtime");
        cfg["Bot:Key"] = Read("bot");
        cfg["Owner:Totp"] = Read("totp");
        cfg["RequireMfa"] = "true";
        if (OtpNet.Base32Encoding.ToBytes(cfg["Owner:Totp"]!).Length < 20)
            throw new InvalidOperationException("Нужен ключ TOTP");
        var tls = X509Certificate2.CreateFromPemFile(
            "/run/secrets/tls.crt",
            "/run/secrets/tls.key"
        );
        var wrapping = X509CertificateLoader.LoadPkcs12FromFile(
            "/run/secrets/protection.pfx",
            Read("protection-pass")
        );
        builder
            .Services.AddDataProtection()
            .SetApplicationName("SausageShop")
            .PersistKeysToFileSystem(new DirectoryInfo("/keys"))
            .ProtectKeysWithCertificate(wrapping);
        builder.WebHost.ConfigureKestrel(k =>
        {
            k.ListenAnyIP(8080);
            k.ListenAnyIP(8443, o => o.UseHttps(tls));
        });
    }

    public static void Monitor(WebApplication app)
    {
        long failures = 0;
        var secure = app.Configuration.GetValue<bool>("SecureMode");
        app.Use(
            async (c, next) =>
            {
                var path = c.Request.Path;
                if (secure && c.Request.IsHttps && !path.StartsWithSegments("/api/v1"))
                {
                    c.Response.StatusCode = 404;
                    return;
                }
                if (secure && !c.Request.IsHttps && path.StartsWithSegments("/api/v1"))
                {
                    c.Response.StatusCode = 404;
                    return;
                }
                if (c.Request.IsHttps)
                    c.Response.Headers.StrictTransportSecurity = "max-age=31536000";
                try
                {
                    await next();
                }
                catch
                {
                    Interlocked.Increment(ref failures);
                    throw;
                }
                if (c.Response.StatusCode >= 500)
                    Interlocked.Increment(ref failures);
            }
        );
        if (secure)
            app.MapGet("/health/operations", async (ShopDb db, CancellationToken ct) =>
                {
                    var errors = Interlocked.Read(ref failures);
                    var overdue = DateTimeOffset.UtcNow.AddMinutes(-10);
                    var pending = await db.Set<Notice>()
                        .CountAsync(
                            n => !n.Done && (n.Attempts >= 10 || n.CreatedAt < overdue),
                            ct
                        );
                    return Results.Text($"{errors} {pending}");
                })
                .AllowAnonymous();
    }
}
