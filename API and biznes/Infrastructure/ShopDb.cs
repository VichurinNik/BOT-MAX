using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Identity.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

namespace Shop;

public sealed class ShopDb(DbContextOptions<ShopDb> options)
    : IdentityDbContext<IdentityUser>(options),
        IStore
{
    protected override void OnModelCreating(ModelBuilder b)
    {
        base.OnModelCreating(b);
        b.Entity<Category>();
        b.Entity<Product>();
        b.Entity<Product>()
            .HasOne<Category>()
            .WithMany()
            .HasForeignKey(x => x.CategoryId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Customer>();
        b.Entity<Ingredient>();
        b.Entity<Recipe>();
        b.Entity<Recipe>()
            .HasOne<Product>()
            .WithMany()
            .HasForeignKey(x => x.ProductId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Part>();
        b.Entity<Part>()
            .HasOne<Recipe>()
            .WithMany(x => x.Items)
            .HasForeignKey(x => x.RecipeId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Part>()
            .HasOne<Ingredient>()
            .WithMany()
            .HasForeignKey(x => x.IngredientId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Pool>();
        b.Entity<Offer>();
        b.Entity<Offer>()
            .HasOne<Pool>()
            .WithMany(x => x.Products)
            .HasForeignKey(x => x.PoolId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Offer>()
            .HasOne<Product>()
            .WithMany()
            .HasForeignKey(x => x.ProductId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Offer>()
            .HasOne<Recipe>()
            .WithMany()
            .HasForeignKey(x => x.RecipeId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Order>();
        b.Entity<Order>()
            .HasOne<Customer>()
            .WithMany()
            .HasForeignKey(x => x.CustomerId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Order>()
            .HasOne<Pool>()
            .WithMany()
            .HasForeignKey(x => x.PoolId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Line>();
        b.Entity<Line>()
            .HasOne<Order>()
            .WithMany(x => x.Items)
            .HasForeignKey(x => x.OrderId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Line>()
            .HasOne<Offer>()
            .WithMany()
            .HasForeignKey(x => x.OfferId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Need>();
        b.Entity<Need>()
            .HasOne<Pool>()
            .WithMany(x => x.Needs)
            .HasForeignKey(x => x.PoolId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<Need>()
            .HasOne<Ingredient>()
            .WithMany()
            .HasForeignKey(x => x.IngredientId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<MaxCart>().HasIndex(x => new { x.UserId, x.PoolId }).IsUnique();
        b.Entity<MaxCart>()
            .HasOne<Pool>()
            .WithMany()
            .HasForeignKey(x => x.PoolId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<MaxCart>()
            .HasOne<Order>()
            .WithMany()
            .HasForeignKey(x => x.DraftId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<MaxCart>()
            .HasOne<Order>()
            .WithMany()
            .HasForeignKey(x => x.EditingOrderId)
            .OnDelete(DeleteBehavior.Restrict);
        b.Entity<MaxCart>().HasIndex(x => x.EditConfirm).IsUnique();
        b.Entity<MaxCart>().HasIndex(x => x.EditCancel).IsUnique();
        b.Entity<Receipt>();
        b.Entity<Notice>();
        b.Entity<History>();

        b.Entity<Pool>().HasIndex(x => x.Status).IsUnique().HasFilter("\"Status\" = 1");
        b.Entity<Offer>().HasIndex(x => new { x.PoolId, x.ProductId }).IsUnique();
        b.Entity<Recipe>().HasIndex(x => new { x.ProductId, x.Version }).IsUnique();
        b.Entity<Customer>().HasIndex(x => x.MaxUserId).IsUnique();
        b.Entity<Receipt>().HasIndex(x => x.Key).IsUnique();
        b.Entity<Line>().HasIndex(x => new { x.OrderId, x.OfferId }).IsUnique();
        b.Entity<Order>().HasIndex(x => new { x.PoolId, x.Status });
        b.Entity<Order>().HasIndex(x => x.DeliveredAt);
        b.Entity<Notice>().HasIndex(x => new { x.Done, x.Until });
        b.Entity<Order>().HasIndex(x => x.ConfirmAction).IsUnique();
        const string priceRule =
            "num_nonnulls(\"PricePerKg\", \"PricePerPiece\") = 1 AND COALESCE(\"PricePerKg\",\"PricePerPiece\") > 0";
        b.Entity<Offer>().ToTable(t => t.HasCheckConstraint("offer_price", priceRule));
        b.Entity<Line>().ToTable(t => t.HasCheckConstraint("line_price", priceRule));
        b.Entity<Product>()
            .ToTable(t =>
                t.HasCheckConstraint(
                    "positive_price",
                    priceRule + " AND \"EstimatedUnitWeightGrams\" > 0"
                )
            );
        b.Entity<Line>()
            .ToTable(t =>
                t.HasCheckConstraint(
                    "positive_line",
                    """ 
"Quantity" >= 0 AND "WeightGrams" >= 0 AND ("Quantity" > 0 OR "WeightGrams" > 0)
AND ("Quantity" = 0 OR "EstimatedUnitWeightGrams" IS NOT NULL)
AND ("WeightGrams" = 0 OR "PricePerKg" IS NOT NULL)
AND "ActualWeightGrams" > 0
"""
                )
            );
        b.Entity<Recipe>()
            .ToTable(t => t.HasCheckConstraint("positive_yield", "\"YieldGrams\" > 0"));
        b.Entity<Part>().ToTable(t => t.HasCheckConstraint("positive_part", "\"Quantity\" > 0"));
    }
}
