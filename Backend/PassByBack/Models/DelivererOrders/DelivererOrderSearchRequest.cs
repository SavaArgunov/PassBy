using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Models.Search;

namespace PassByBack.Models.DelivererOrders;

public class DelivererOrderSearchRequest : CompatibleSearchOptions, IValidatableObject
{
    /// <summary>
    /// Обране замовлення замовника. Якщо задано, значення параметрів беруться з нього,
    /// а прямі Weight/Length/Depth/Height/MinReward/MaxReward не приймаються.
    /// </summary>
    [Range(1, long.MaxValue)]
    public long? RequesterOrderId { get; set; }

    [ModelBinder(typeof(SearchDepartureTimeModelBinder))]
    public DateTimeOffset? DepartureFrom { get; set; }

    [ModelBinder(typeof(SearchDepartureTimeModelBinder))]
    public DateTimeOffset? DepartureTo { get; set; }

    public decimal? Weight { get; set; }
    public decimal? Length { get; set; }
    public decimal? Depth { get; set; }
    public decimal? Height { get; set; }
    public decimal? MinReward { get; set; }
    public decimal? MaxReward { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (RequesterOrderId is not null)
        {
            foreach (var error in ValidateOrderMode())
            {
                yield return error;
            }

            yield break;
        }

        foreach (var (name, value) in new (string, object?)[]
                 {
                     (nameof(UseWeight), UseWeight), (nameof(UseLength), UseLength),
                     (nameof(UseDepth), UseDepth), (nameof(UseHeight), UseHeight),
                     (nameof(UsePrice), UsePrice), (nameof(UseRoute), UseRoute),
                     (nameof(MaxExtraDistanceMeters), MaxExtraDistanceMeters),
                     (nameof(MaxExtraTimeMinutes), MaxExtraTimeMinutes)
                 })
        {
            if (value is not null)
            {
                yield return new ValidationResult(
                    $"{name} requires RequesterOrderId.", new[] { name });
            }
        }

        var capacityFields = new[]
        {
            (nameof(Weight), Weight),
            (nameof(Length), Length),
            (nameof(Depth), Depth),
            (nameof(Height), Height)
        };

        foreach (var (name, value) in capacityFields)
        {
            if (value is decimal number &&
                (number <= 0 || number > 999999999.999m ||
                 decimal.Round(number, 3) != number))
            {
                yield return new ValidationResult(
                    $"{name} must be positive and fit decimal(12,3).",
                    new[] { name });
            }
        }

        var rewardFields = new[]
        {
            (nameof(MinReward), MinReward),
            (nameof(MaxReward), MaxReward)
        };

        foreach (var (name, value) in rewardFields)
        {
            if (value is decimal number &&
                (number < 0 || number > 9999999999999999.99m ||
                 decimal.Round(number, 2) != number))
            {
                yield return new ValidationResult(
                    $"{name} must be non-negative and fit decimal(18,2).",
                    new[] { name });
            }
        }

        if (MinReward > MaxReward)
        {
            yield return new ValidationResult(
                "Minimum reward cannot exceed maximum reward.",
                new[] { nameof(MinReward), nameof(MaxReward) });
        }

        if (DepartureFrom > DepartureTo)
        {
            yield return new ValidationResult(
                "Departure from cannot exceed departure to.",
                new[] { nameof(DepartureFrom), nameof(DepartureTo) });
        }

        if (SortBy is not (null or "rewardAsc" or "rewardDesc" or "departureSoonest"))
        {
            yield return new ValidationResult(
                "SortBy must be rewardAsc, rewardDesc or departureSoonest.",
                new[] { nameof(SortBy) });
        }
    }

    private IEnumerable<ValidationResult> ValidateOrderMode()
    {
        var direct = new (string, object?)[]
        {
            (nameof(Weight), Weight), (nameof(Length), Length), (nameof(Depth), Depth),
            (nameof(Height), Height), (nameof(MinReward), MinReward), (nameof(MaxReward), MaxReward)
        };

        foreach (var (name, value) in direct)
        {
            if (value is not null)
            {
                yield return new ValidationResult(
                    $"{name} is taken from the requester order and cannot be set with RequesterOrderId.",
                    new[] { name });
            }
        }

        foreach (var error in ValidateOptions())
        {
            yield return error;
        }

        if (DepartureFrom > DepartureTo)
        {
            yield return new ValidationResult(
                "Departure from cannot exceed departure to.",
                new[] { nameof(DepartureFrom), nameof(DepartureTo) });
        }

        if (SortBy is not (null or SortByRouteCompatibility))
        {
            yield return new ValidationResult(
                "SortBy must be routeCompatibility when RequesterOrderId is set.",
                new[] { nameof(SortBy) });
        }
    }
}
