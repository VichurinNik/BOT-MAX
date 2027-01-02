namespace Shop;

public abstract class Row
{
    public long Id { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
}

public abstract class ActiveRow : Row
{
    public bool IsActive { get; set; } = true;
}

public sealed class Category : ActiveRow
{
    public string Name { get; set; } = "";
}

public sealed class Product : ActiveRow
{
    public string Name { get; set; } = "";
    public string? Description { get; set; }
    public long? CategoryId { get; set; }
    public decimal? PricePerKg { get; set; }
    public decimal? PricePerPiece { get; set; }
    public decimal? EstimatedUnitWeightGrams { get; set; }
    public string? ImageUrl { get; set; }
    public string[] Aliases { get; set; } = [];
}

public sealed class Customer : ActiveRow
{
    public long? MaxUserId { get; set; }
    public string? ContactFormJson { get; set; }
    public string? FirstName { get; set; }
    public string? LastName { get; set; }
    public string DisplayName { get; set; } = "";
    public string? PhoneNumber { get; set; }
    public string? DeliveryAddress { get; set; }
    public string? Notes { get; set; }
}

public sealed class Ingredient : ActiveRow
{
    public string Name { get; set; } = "";
    public Unit Unit { get; set; }
    public string? Category { get; set; }
    public decimal? Cost { get; set; }
    public string? Notes { get; set; }
}

public sealed class Recipe : ActiveRow
{
    public long ProductId { get; set; }
    public string Name { get; set; } = "";
    public int Version { get; set; }
    public decimal YieldGrams { get; set; }
    public string? Description { get; set; }
    public string? Notes { get; set; }
    public List<Part> Items { get; set; } = [];
}

public sealed class Part : Row
{
    public long RecipeId { get; set; }
    public long IngredientId { get; set; }
    public decimal Quantity { get; set; }
    public Unit Unit { get; set; }
    public string? Notes { get; set; }
}

public sealed class Pool : Row
{
    public string Name { get; set; } = "";
    public string? Description { get; set; }
    public Stage Status { get; set; }
    public DateTimeOffset? OpenedAt { get; set; }
    public DateTimeOffset? Deadline { get; set; }
    public DateTimeOffset? ClosedAt { get; set; }
    public DateOnly? ProductionDate { get; set; }
    public DateOnly? DeliveryDate { get; set; }
    public DateTimeOffset? CompletedAt { get; set; }
    public long? MaxChatId { get; set; }
    public List<Offer> Products { get; set; } = [];
    public List<Need> Needs { get; set; } = [];
}

public sealed class Offer : Row
{
    public long PoolId { get; set; }
    public long ProductId { get; set; }
    public string Name { get; set; } = "";
    public string[] Aliases { get; set; } = [];
    public decimal? PricePerKg { get; set; }
    public decimal? PricePerPiece { get; set; }
    public decimal? EstimatedUnitWeightGrams { get; set; }
    public long? RecipeId { get; set; }
    public int? Limit { get; set; }
}

public sealed class Order : Row
{
    public long CustomerId { get; set; }
    public long PoolId { get; set; }
    public Status Status { get; set; }
    public Source Source { get; set; }
    public decimal EstimatedTotal { get; set; }
    public decimal? FinalTotal { get; set; }
    public string? DeliveryCity { get; set; }
    public decimal? DistanceKm { get; set; }
    public decimal? QuotedDeliveryFee { get; set; }
    public decimal? DeliveryFee { get; set; }
    public decimal? AmountDue =>
        Status is Status.Cancelled or Status.Rejected
            ? null
            : (FinalTotal ?? EstimatedTotal) + (DeliveryFee ?? 0m);
    public string? Notes { get; set; }
    public string? DeliveryAddress { get; set; }
    public string? RecipientFirstName { get; set; }
    public string? RecipientLastName { get; set; }
    public string? RecipientPhone { get; set; }
    public string? RejectionReason { get; set; }
    public DateTimeOffset? ConfirmedAt { get; set; }
    public DateTimeOffset? CancelledAt { get; set; }
    public DateTimeOffset? DeliveredAt { get; set; }
    public List<Line> Items { get; set; } = [];
    public Guid ConfirmAction { get; set; } = Guid.NewGuid();
    public Guid CancelAction { get; set; } = Guid.NewGuid();
    public long? ChatId { get; set; }
}

public sealed class Line : Row
{
    public long OrderId { get; set; }
    public long OfferId { get; set; }
    public int WeightGrams { get; set; }
    public int Quantity { get; set; }
    public decimal? EstimatedUnitWeightGrams { get; set; }
    public decimal EstimatedWeightGrams { get; set; }
    public decimal? ActualWeightGrams { get; set; }
    public decimal? PricePerKg { get; set; }
    public decimal? PricePerPiece { get; set; }
    public decimal EstimatedPrice { get; set; }
    public decimal? FinalPrice { get; set; }
}

public sealed class Need : Row
{
    public long PoolId { get; set; }
    public long IngredientId { get; set; }
    public string Name { get; set; } = "";
    public Unit Unit { get; set; }
    public decimal Quantity { get; set; }
    public bool Purchased { get; set; }
}

public sealed class MaxCart : Row
{
    public long UserId { get; set; }
    public long PoolId { get; set; }
    public int Version { get; set; }
    public string ItemsJson { get; set; } = "[]";
    public long? DraftId { get; set; }
    public long? EditingOrderId { get; set; }
    public Guid? OriginalAction { get; set; }
    public Guid? EditConfirm { get; set; }
    public Guid? EditCancel { get; set; }

    public void Clear()
    {
        ItemsJson = "[]";
        DraftId = EditingOrderId = null;
        EditConfirm = EditCancel = OriginalAction = null;
    }
}

public sealed class Receipt : Row
{
    public string Key { get; set; } = "";
    public long UserId { get; set; }
    public string Result { get; set; } = "";
}

public sealed class Notice : Row
{
    public string Kind { get; set; } = "";
    public long Target { get; set; }
    public string Payload { get; set; } = "";
    public DateTimeOffset? Until { get; set; }
    public Guid? Lease { get; set; }
    public int Attempts { get; set; }
    public string? Error { get; set; }
    public bool Done { get; set; }
}

public sealed class History : Row
{
    public string Entity { get; set; } = "";
    public long EntityId { get; set; }
    public string Action { get; set; } = "";
    public string? Reason { get; set; }
}
