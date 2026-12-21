using System.ComponentModel.DataAnnotations;

namespace PassByBack.Models.Search;

/// <summary>Маршрутна сумісність знайденого замовлення з обраним замовленням ініціатора.</summary>
/// <param name="IncompatibilityWeight">Вага маршрутної несумісності = додатковий час кур'єра, секунди.</param>
public record RouteCompatibilityResponse(
    double IncompatibilityWeight,
    double ExtraDistanceMeters,
    double OriginalDurationSeconds,
    double DurationWithParcelSeconds);

/// <summary>Фактично застосований пошуковий контекст, сформований з обраного замовлення.</summary>
public record SearchContextResponse(
    long OrderId,
    bool UseWeight,
    bool UseLength,
    bool UseDepth,
    bool UseHeight,
    bool UsePrice,
    bool UseRoute,
    double? MaxExtraDistanceMeters,
    double? MaxExtraTimeMinutes,
    DateTime? DepartureFromUtc,
    DateTime? DepartureToUtc);

/// <summary>Поля пошуку за обраним замовленням, спільні для обох напрямків.</summary>
public abstract class CompatibleSearchOptions
{
    /// <summary>Чи враховувати вагу посилки / обмеження ваги. За замовчуванням true.</summary>
    public bool? UseWeight { get; set; }
    public bool? UseLength { get; set; }
    public bool? UseDepth { get; set; }
    public bool? UseHeight { get; set; }

    /// <summary>Чи враховувати перетин цінових діапазонів. За замовчуванням true.</summary>
    public bool? UsePrice { get; set; }

    /// <summary>
    /// Чи враховувати маршрутну сумісність (геодезичний відбір, дорожній розрахунок, фільтри
    /// maxExtra*, сортування за вагою несумісності). За замовчуванням true.
    /// </summary>
    public bool? UseRoute { get; set; }

    /// <summary>Максимальний додатковий геодезичний шлях, м (попередній відбір). За замовчуванням 25000.</summary>
    public double? MaxExtraDistanceMeters { get; set; }

    /// <summary>Максимальний додатковий час кур'єра по дорогах, хв. Без значення — без обмеження.</summary>
    public double? MaxExtraTimeMinutes { get; set; }

    [DisplayFormat(ConvertEmptyStringToNull = false)]
    public string? SortBy { get; set; }

    public const string SortByRouteCompatibility = "routeCompatibility";

    protected IEnumerable<ValidationResult> ValidateOptions()
    {
        if (MaxExtraDistanceMeters is { } meters && (double.IsNaN(meters) || meters < 0 || meters > 1_000_000))
        {
            yield return new ValidationResult(
                "MaxExtraDistanceMeters must be between 0 and 1000000.",
                new[] { nameof(MaxExtraDistanceMeters) });
        }

        if (MaxExtraTimeMinutes is { } minutes && (double.IsNaN(minutes) || minutes < 0 || minutes > 100_000))
        {
            yield return new ValidationResult(
                "MaxExtraTimeMinutes must be between 0 and 100000.",
                new[] { nameof(MaxExtraTimeMinutes) });
        }
    }
}
