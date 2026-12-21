using Microsoft.Extensions.Options;

namespace PassByBack.Services.Routing;

/// <summary>
/// Один випадок оцінки: маршрут кур'єра A→D і посилка, яку треба забрати в B та вручити в C.
/// <paramref name="Key"/> — довільний ідентифікатор для звʼязку з результатом.
/// </summary>
public sealed record RouteCase(long Key, GeoPoint CourierStart, GeoPoint CourierEnd, GeoPoint Pickup, GeoPoint Delivery);

/// <summary>
/// Маршрутна несумісність. <see cref="Weight"/> — додатковий час кур'єра (секунди) на заїзд по посилку
/// й доставку відносно його початкового маршруту A→D: max(0, t(A→B)+t(B→C)+t(C→D)−t(A→D)).
/// Чим менша вага, тим краща сумісність; 0 — посилка по дорозі.
/// </summary>
public sealed record RouteIncompatibility(
    double Weight,
    double ExtraDistanceMeters,
    double OriginalDurationSeconds,
    double OriginalDistanceMeters,
    double WithParcelDurationSeconds,
    double WithParcelDistanceMeters);

public sealed class RouteIncompatibilityCalculator(IRouteProvider routes, IOptions<RoutingOptions> options)
{
    private readonly int _chunkSize = Math.Max(1, options.Value.MatrixChunkSize);

    /// <summary>
    /// Для кожного випадку повертає вагу несумісності; випадків, де хоч одна ділянка
    /// (A→D, A→B, B→C, C→D) не прокладається дорогами, у результаті немає.
    /// </summary>
    public async Task<IReadOnlyDictionary<long, RouteIncompatibility>> CalculateAsync(
        IReadOnlyList<RouteCase> cases, CancellationToken cancellationToken)
    {
        var result = new Dictionary<long, RouteIncompatibility>();

        foreach (var chunk in cases.Chunk(_chunkSize))
        {
            // Кожна ділянка — окрема матриця, з якої потрібна лише діагональ (пара i→i).
            var direct = Pairs(chunk.Select(x => x.CourierStart), chunk.Select(x => x.CourierEnd), cancellationToken);
            var toPickup = Pairs(chunk.Select(x => x.CourierStart), chunk.Select(x => x.Pickup), cancellationToken);
            var carry = Pairs(chunk.Select(x => x.Pickup), chunk.Select(x => x.Delivery), cancellationToken);
            var home = Pairs(chunk.Select(x => x.Delivery), chunk.Select(x => x.CourierEnd), cancellationToken);
            await Task.WhenAll(direct, toPickup, carry, home);

            for (var i = 0; i < chunk.Length; i++)
            {
                var (d, a, c, h) = (direct.Result[i], toPickup.Result[i], carry.Result[i], home.Result[i]);
                if (d is null || a is null || c is null || h is null)
                {
                    continue;
                }

                var withParcelTime = a.Value.Seconds + c.Value.Seconds + h.Value.Seconds;
                var withParcelDistance = a.Value.Meters + c.Value.Meters + h.Value.Meters;
                result[chunk[i].Key] = new RouteIncompatibility(
                    Math.Max(0, withParcelTime - d.Value.Seconds),
                    Math.Max(0, withParcelDistance - d.Value.Meters),
                    d.Value.Seconds, d.Value.Meters,
                    withParcelTime, withParcelDistance);
            }
        }

        return result;
    }

    private async Task<(double Seconds, double Meters)?[]> Pairs(
        IEnumerable<GeoPoint> origins, IEnumerable<GeoPoint> destinations, CancellationToken cancellationToken)
    {
        var sources = origins.ToList();
        var matrix = await routes.GetMatrixAsync(sources, destinations.ToList(), cancellationToken);
        var pairs = new (double, double)?[sources.Count];
        for (var i = 0; i < pairs.Length; i++)
        {
            if (matrix.DurationsSeconds[i][i] is { } seconds && matrix.DistancesMeters[i][i] is { } meters)
            {
                pairs[i] = (seconds, meters);
            }
        }

        return pairs;
    }
}
