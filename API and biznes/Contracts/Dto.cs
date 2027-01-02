namespace Shop;

public record Page<T>(int Total, List<T> Items);

public record Login(string UserName, string Password, string? Code = null);

public record Refresh(string RefreshToken);

public record ProductInput(
    string Name,
    decimal? PricePerKg,
    decimal? PricePerPiece,
    decimal? EstimatedUnitWeightGrams,
    string[]? Aliases,
    string? Description,
    long? CategoryId,
    string? ImageUrl
);

public record CategoryInput(string Name);

public record CustomerInput(
    string DisplayName,
    string? FirstName,
    string? LastName,
    string? PhoneNumber,
    string? DeliveryAddress,
    string? Notes
);

public record IngredientInput(
    string Name,
    Unit Unit,
    string? Category,
    decimal? Cost,
    string? Notes
);

public record PartInput(long IngredientId, decimal Quantity, Unit Unit, string? Notes);

public record RecipeInput(
    long ProductId,
    string Name,
    decimal YieldGrams,
    PartInput[] Items,
    string? Description,
    string? Notes
);

public record Scale(decimal Grams);

public record OfferInput(long ProductId, int? Limit);

public record PoolInput(
    string Name,
    OfferInput[] Products,
    string? Description,
    DateTimeOffset? Deadline,
    DateOnly? ProductionDate,
    DateOnly? DeliveryDate
);

public record ItemInput(long ProductId, int Quantity = 0, int WeightGrams = 0);

public record DeliveryInput(
    string City,
    decimal? DistanceKm = null,
    decimal? Fee = null,
    decimal? RatePerKm = null
);

public record ReviewInput(
    [property: System.Text.Json.Serialization.JsonRequired] bool Approve,
    DateTimeOffset UpdatedAt,
    string? Reason = null
);

public record OrderInput(
    long CustomerId,
    long PoolId,
    ItemInput[] Items,
    string? Notes,
    string? DeliveryAddress,
    string? Reason
);

public record Weight(long ItemId, decimal ActualWeightGrams);

public record WeighInput(Weight[] Items);

public record ContactInput(
    long UserId,
    long ChatId,
    string EventId,
    string Action,
    Guid? Token = null,
    string? Value = null,
    long? OrderId = null,
    DateTimeOffset? Timestamp = null
);

public record MaxEvent(
    string EventType,
    long ChatId,
    long UserId,
    string? MessageId,
    string? DisplayName,
    string? Text,
    DateTimeOffset Timestamp,
    string? CallbackId,
    Guid? ActionId,
    ItemInput[]? Items
);

public record Ack(Guid Lease, bool Success, string? Error = null, bool Permanent = false);

public record CartCommand(
    long UserId,
    long PoolId,
    string EventId,
    string Action,
    int Version = -1,
    long? ProductId = null,
    int Quantity = 0,
    int WeightGrams = 0,
    long? OrderId = null,
    string? MessageId = null,
    string? CallbackId = null
);

public record CartItem(
    long ProductId,
    string Name,
    int Quantity,
    int WeightGrams,
    decimal EstimatedWeightGrams,
    decimal EstimatedPrice
);

public record CartView(
    long PoolId,
    int Version,
    List<CartItem> Items,
    decimal EstimatedTotal,
    long? EditingOrderId,
    long? OrderId,
    Guid? ConfirmAction,
    Guid? CancelAction
);

public record DeliveryTerms(string City, decimal FreeFromRub)
{
    public bool DependsOnDistance => true;
}

public record Preview(
    DeliveryTerms Delivery,
    long OrderId,
    decimal EstimatedTotal,
    Guid ConfirmAction,
    Guid CancelAction,
    object Items,
    Status Status,
    long PoolId,
    DateOnly? DeliveryDate,
    long? EditingOrderId = null
);

public record CategoryView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    bool IsActive,
    string Name
)
{
    public static CategoryView From(Category x) =>
        new(x.Id, x.CreatedAt, x.UpdatedAt, x.IsActive, x.Name);
}

public record ProductView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    bool IsActive,
    string Name,
    string? Description,
    long? CategoryId,
    decimal? PricePerKg,
    decimal? PricePerPiece,
    decimal? EstimatedUnitWeightGrams,
    string? ImageUrl,
    string[] Aliases
)
{
    public bool CanOrderPieces => EstimatedUnitWeightGrams.HasValue;
    public bool CanOrderByWeight => PricePerKg.HasValue;

    public static ProductView From(Product x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.IsActive,
            x.Name,
            x.Description,
            x.CategoryId,
            x.PricePerKg,
            x.PricePerPiece,
            x.EstimatedUnitWeightGrams,
            x.ImageUrl,
            x.Aliases
        );
}

public record CustomerView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    bool IsActive,
    long? MaxUserId,
    string? FirstName,
    string? LastName,
    string DisplayName,
    string? PhoneNumber,
    string? DeliveryAddress,
    string? Notes
)
{
    public static CustomerView From(Customer x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.IsActive,
            x.MaxUserId,
            x.FirstName,
            x.LastName,
            x.DisplayName,
            x.PhoneNumber,
            x.DeliveryAddress,
            x.Notes
        );
}

public record IngredientView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    bool IsActive,
    string Name,
    Unit Unit,
    string? Category,
    decimal? Cost,
    string? Notes
)
{
    public static IngredientView From(Ingredient x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.IsActive,
            x.Name,
            x.Unit,
            x.Category,
            x.Cost,
            x.Notes
        );
}

public record RecipeView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    bool IsActive,
    long ProductId,
    string Name,
    int Version,
    decimal YieldGrams,
    string? Description,
    string? Notes,
    List<PartView> Items
)
{
    public static RecipeView From(Recipe x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.IsActive,
            x.ProductId,
            x.Name,
            x.Version,
            x.YieldGrams,
            x.Description,
            x.Notes,
            x.Items.Select(PartView.From).ToList()
        );
}

public record PartView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    long RecipeId,
    long IngredientId,
    decimal Quantity,
    Unit Unit,
    string? Notes
)
{
    public static PartView From(Part x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.RecipeId,
            x.IngredientId,
            x.Quantity,
            x.Unit,
            x.Notes
        );
}

public record PoolView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    string Name,
    string? Description,
    Stage Status,
    DateTimeOffset? OpenedAt,
    DateTimeOffset? Deadline,
    DateTimeOffset? ClosedAt,
    DateOnly? ProductionDate,
    DateOnly? DeliveryDate,
    DateTimeOffset? CompletedAt,
    long? MaxChatId,
    List<OfferView> Products,
    List<NeedView> Needs
)
{
    public static PoolView From(Pool x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.Name,
            x.Description,
            x.Status,
            x.OpenedAt,
            x.Deadline,
            x.ClosedAt,
            x.ProductionDate,
            x.DeliveryDate,
            x.CompletedAt,
            x.MaxChatId,
            x.Products.Select(OfferView.From).ToList(),
            x.Needs.Select(NeedView.From).ToList()
        );
}

public record OfferView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    long PoolId,
    long ProductId,
    string Name,
    string[] Aliases,
    decimal? PricePerKg,
    decimal? PricePerPiece,
    decimal? EstimatedUnitWeightGrams,
    long? RecipeId,
    int? Limit
)
{
    public bool CanOrderPieces => EstimatedUnitWeightGrams.HasValue;
    public bool CanOrderByWeight => PricePerKg.HasValue;

    public static OfferView From(Offer x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.PoolId,
            x.ProductId,
            x.Name,
            x.Aliases,
            x.PricePerKg,
            x.PricePerPiece,
            x.EstimatedUnitWeightGrams,
            x.RecipeId,
            x.Limit
        );
}

public record OrderView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    long CustomerId,
    long PoolId,
    Status Status,
    Source Source,
    decimal EstimatedTotal,
    decimal? FinalTotal,
    string? DeliveryCity,
    decimal? DistanceKm,
    decimal? QuotedDeliveryFee,
    decimal? DeliveryFee,
    decimal? AmountDue,
    string? Notes,
    string? DeliveryAddress,
    string? RecipientFirstName,
    string? RecipientLastName,
    string? RecipientPhone,
    string? RejectionReason,
    DateTimeOffset? ConfirmedAt,
    DateTimeOffset? CancelledAt,
    DateTimeOffset? DeliveredAt,
    List<LineView> Items,
    Guid ConfirmAction,
    Guid CancelAction,
    long? ChatId
)
{
    public static OrderView From(Order x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.CustomerId,
            x.PoolId,
            x.Status,
            x.Source,
            x.EstimatedTotal,
            x.FinalTotal,
            x.DeliveryCity,
            x.DistanceKm,
            x.QuotedDeliveryFee,
            x.DeliveryFee ?? 0m,
            x.AmountDue,
            x.Notes,
            x.DeliveryAddress,
            x.RecipientFirstName,
            x.RecipientLastName,
            x.RecipientPhone,
            x.RejectionReason,
            x.ConfirmedAt,
            x.CancelledAt,
            x.DeliveredAt,
            x.Items.Select(LineView.From).ToList(),
            x.ConfirmAction,
            x.CancelAction,
            x.ChatId
        );
}

public record LineView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    long OrderId,
    long OfferId,
    int Quantity,
    int WeightGrams,
    decimal? EstimatedUnitWeightGrams,
    decimal EstimatedWeightGrams,
    decimal? ActualWeightGrams,
    decimal? PricePerKg,
    decimal? PricePerPiece,
    decimal EstimatedPrice,
    decimal? FinalPrice
)
{
    public static LineView From(Line x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.OrderId,
            x.OfferId,
            x.Quantity,
            x.WeightGrams,
            x.EstimatedUnitWeightGrams,
            x.EstimatedWeightGrams,
            x.ActualWeightGrams,
            x.PricePerKg,
            x.PricePerPiece,
            x.EstimatedPrice,
            x.FinalPrice
        );
}

public record NeedView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    long PoolId,
    long IngredientId,
    string Name,
    Unit Unit,
    decimal Quantity,
    bool Purchased
)
{
    public static NeedView From(Need x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.PoolId,
            x.IngredientId,
            x.Name,
            x.Unit,
            x.Quantity,
            x.Purchased
        );
}

public record ReceiptView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    string Key,
    long UserId,
    string Result
)
{
    public static ReceiptView From(Receipt x) =>
        new(x.Id, x.CreatedAt, x.UpdatedAt, x.Key, x.UserId, x.Result);
}

public record NoticeView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    string Kind,
    long Target,
    string Payload,
    DateTimeOffset? Until,
    Guid? Lease,
    int Attempts,
    bool Done,
    string? Error
)
{
    public static NoticeView From(Notice x) =>
        new(
            x.Id,
            x.CreatedAt,
            x.UpdatedAt,
            x.Kind,
            x.Target,
            x.Payload,
            x.Until,
            x.Lease,
            x.Attempts,
            x.Done,
            x.Error
        );
}

public record HistoryView(
    long Id,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt,
    string Entity,
    long EntityId,
    string Action,
    string? Reason
)
{
    public static HistoryView From(History x) =>
        new(x.Id, x.CreatedAt, x.UpdatedAt, x.Entity, x.EntityId, x.Action, x.Reason);
}
