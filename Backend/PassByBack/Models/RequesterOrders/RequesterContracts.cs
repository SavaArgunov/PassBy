using System.ComponentModel.DataAnnotations;

namespace PassByBack.Models.RequesterOrders;

public class ShipmentRequest : IValidatableObject
{
    [Required, StringLength(200, MinimumLength = 1)]
    public string Name { get; set; } = "";

    [StringLength(2000)]
    public string? Description { get; set; }

    [Required, Range(typeof(decimal), "0.001", "999999999.999")]
    public decimal? Weight { get; set; }

    [Required, Range(typeof(decimal), "0.001", "999999999.999")]
    public decimal? Length { get; set; }

    [Required, Range(typeof(decimal), "0.001", "999999999.999")]
    public decimal? Depth { get; set; }

    [Required, Range(typeof(decimal), "0.001", "999999999.999")]
    public decimal? Height { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (string.IsNullOrWhiteSpace(Name))
            yield return new ValidationResult("Name is required.", new[] { nameof(Name) });
        foreach (var (field, value) in new[]
        {
            (nameof(Weight), Weight), (nameof(Length), Length),
            (nameof(Depth), Depth), (nameof(Height), Height)
        })
        {
            if (value is decimal number && decimal.Round(number, 3) != number)
                yield return new ValidationResult($"{field} supports at most three decimal places.", new[] { field });
        }
    }
}

public class RequesterOrderRequest : IValidatableObject
{
    [Required, Range(typeof(long), "1", "9223372036854775807")]
    public long? ShipmentId { get; set; }

    [Required, Range(-90, 90)]
    public double? ReceivingLatitude { get; set; }

    [Required, Range(-180, 180)]
    public double? ReceivingLongitude { get; set; }

    [Required, Range(-90, 90)]
    public double? DestinationLatitude { get; set; }

    [Required, Range(-180, 180)]
    public double? DestinationLongitude { get; set; }

    public decimal? MinPriceWithoutCommission { get; set; }
    public decimal? MaxPriceWithoutCommission { get; set; }
    public bool SaveAsDraft { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        foreach (var (field, value) in new[]
        {
            (nameof(MinPriceWithoutCommission), MinPriceWithoutCommission),
            (nameof(MaxPriceWithoutCommission), MaxPriceWithoutCommission)
        })
        {
            if (value is decimal number &&
                (number < 0 || number > 9999999999999999.99m || decimal.Round(number, 2) != number))
                yield return new ValidationResult($"{field} must be non-negative and support at most two decimal places.", new[] { field });
        }

        if (MinPriceWithoutCommission.HasValue && MaxPriceWithoutCommission.HasValue &&
            MinPriceWithoutCommission > MaxPriceWithoutCommission)
            yield return new ValidationResult("Minimum price cannot exceed maximum price.", new[]
            {
                nameof(MinPriceWithoutCommission), nameof(MaxPriceWithoutCommission)
            });
    }
}

public record ShipmentResponse(
    long ShipmentId,
    string Name,
    string? Description,
    decimal Weight,
    decimal Length,
    decimal Depth,
    decimal Height);

public record RequesterOrderResponse(
    long DeliveryRequesterIntentId,
    long DeliveryRequesterShipmentId,
    double ReceivingLatitude,
    double ReceivingLongitude,
    double DestinationLatitude,
    double DestinationLongitude,
    decimal? MinPriceWithoutCommission,
    decimal? MaxPriceWithoutCommission,
    DateTime CreatedAtUtc,
    string OrderStatusCode,
    string ShipmentName,
    string? ShipmentDescription,
    decimal ShipmentWeight,
    decimal ShipmentLength,
    decimal ShipmentDepth,
    decimal ShipmentHeight);

public record RequesterOrderStatusResponse(
    long DeliveryRequesterIntentId,
    string PreviousOrderStatusCode,
    string OrderStatusCode,
    bool WasChanged);
