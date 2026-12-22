using System.ComponentModel.DataAnnotations;

namespace PassByBack.Models.Search;

/// <summary>Параметри пошуку замовлень замовників за обраним замовленням кур'єра.</summary>
public class RequesterOrderSearchRequest : CompatibleSearchOptions, IValidatableObject
{
    [Required]
    [Range(1, long.MaxValue)]
    public long? DelivererOrderId { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        foreach (var error in ValidateOptions())
        {
            yield return error;
        }

        if (SortBy is not (null or SortByRouteCompatibility))
        {
            yield return new ValidationResult(
                "SortBy must be routeCompatibility.",
                new[] { nameof(SortBy) });
        }
    }
}

public record RequesterOrderSearchResponse(
    long DeliveryRequesterIntentId,
    long AuthorDeliveryRequesterUserId,

    double ReceivingLatitude,
    double ReceivingLongitude,

    double DestinationLatitude,
    double DestinationLongitude,

    string ShipmentName,
    string? ShipmentDescription,
    decimal ShipmentWeight,
    decimal ShipmentLength,
    decimal ShipmentDepth,
    decimal ShipmentHeight,

    decimal? MinPriceWithoutCommission,
    decimal? MaxPriceWithoutCommission,

    DateTime CreatedAtUtc,

    RouteCompatibilityResponse? Route);

public record RequesterOrderSearchPage(
    IReadOnlyList<RequesterOrderSearchResponse> Items,
    int Page,
    int PageSize,
    bool HasMore,
    SearchContextResponse Context);
