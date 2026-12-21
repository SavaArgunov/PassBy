namespace PassByBack.Services.Routing;

/// <summary>Географічна точка (WGS 84).</summary>
public readonly record struct GeoPoint(double Latitude, double Longitude);

/// <summary>Маршрут через задані точки: час у секундах, довжина в метрах.</summary>
public sealed record RouteResult(double DurationSeconds, double DistanceMeters);

/// <summary>
/// Матриця «з кожного джерела до кожного пункту призначення» по дорожній мережі.
/// Елемент null означає, що маршруту між точками немає.
/// </summary>
public sealed record RouteMatrix(double?[][] DurationsSeconds, double?[][] DistancesMeters);

/// <summary>Маршрутизатор на основі даних OpenStreetMap. Backend залежить лише від цього інтерфейсу.</summary>
public interface IRouteProvider
{
    /// <summary>Найшвидший маршрут через усі точки по порядку; null, якщо маршруту немає.</summary>
    Task<RouteResult?> GetRouteAsync(IReadOnlyList<GeoPoint> waypoints, CancellationToken cancellationToken);

    /// <summary>Матриця часу й відстаней між наборами точок.</summary>
    Task<RouteMatrix> GetMatrixAsync(
        IReadOnlyList<GeoPoint> sources,
        IReadOnlyList<GeoPoint> destinations,
        CancellationToken cancellationToken);
}

/// <summary>Маршрутизатор недоступний або повернув помилку.</summary>
public sealed class RoutingUnavailableException(string message, Exception? inner = null)
    : Exception(message, inner);
