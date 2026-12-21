using System.Globalization;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Options;

namespace PassByBack.Services.Routing;

/// <summary>Клієнт HTTP API OSRM (/route/v1 та /table/v1).</summary>
public sealed class OsrmRouteProvider(HttpClient http, IOptions<RoutingOptions> options) : IRouteProvider
{
    private readonly RoutingOptions _options = options.Value;

    public async Task<RouteResult?> GetRouteAsync(
        IReadOnlyList<GeoPoint> waypoints, CancellationToken cancellationToken)
    {
        if (waypoints.Count < 2)
        {
            throw new ArgumentException("A route needs at least two points.", nameof(waypoints));
        }

        var url = $"route/v1/{_options.Profile}/{FormatPoints(waypoints)}?overview=false&steps=false&alternatives=false";
        using var document = await GetJsonAsync(url, "NoRoute", cancellationToken);
        if (document is null)
        {
            return null;
        }

        var route = document.RootElement.GetProperty("routes")[0];
        return new RouteResult(route.GetProperty("duration").GetDouble(), route.GetProperty("distance").GetDouble());
    }

    public async Task<RouteMatrix> GetMatrixAsync(
        IReadOnlyList<GeoPoint> sources, IReadOnlyList<GeoPoint> destinations, CancellationToken cancellationToken)
    {
        if (sources.Count == 0 || destinations.Count == 0)
        {
            throw new ArgumentException("Sources and destinations cannot be empty.");
        }

        var all = sources.Concat(destinations).ToList();
        var sourceIndexes = string.Join(';', Enumerable.Range(0, sources.Count));
        var destinationIndexes = string.Join(';', Enumerable.Range(sources.Count, destinations.Count));
        var url = $"table/v1/{_options.Profile}/{FormatPoints(all)}" +
                  $"?sources={sourceIndexes}&destinations={destinationIndexes}&annotations=duration,distance";

        using var document = await GetJsonAsync(url, null, cancellationToken)
            ?? throw new RoutingUnavailableException("OSRM returned no table.");
        var root = document.RootElement;
        return new RouteMatrix(
            ReadMatrix(root.GetProperty("durations"), sources.Count, destinations.Count),
            ReadMatrix(root.GetProperty("distances"), sources.Count, destinations.Count));
    }

    internal static string FormatPoints(IEnumerable<GeoPoint> points)
    {
        var builder = new StringBuilder();
        foreach (var point in points)
        {
            if (builder.Length > 0)
            {
                builder.Append(';');
            }

            // OSRM очікує порядок «довгота,широта».
            builder.Append(point.Longitude.ToString("R", CultureInfo.InvariantCulture))
                .Append(',')
                .Append(point.Latitude.ToString("R", CultureInfo.InvariantCulture));
        }

        return builder.ToString();
    }

    internal static double?[][] ReadMatrix(JsonElement element, int rows, int columns)
    {
        if (element.ValueKind != JsonValueKind.Array || element.GetArrayLength() != rows)
        {
            throw new RoutingUnavailableException("OSRM returned a matrix of unexpected size.");
        }

        var result = new double?[rows][];
        var r = 0;
        foreach (var row in element.EnumerateArray())
        {
            if (row.ValueKind != JsonValueKind.Array || row.GetArrayLength() != columns)
            {
                throw new RoutingUnavailableException("OSRM returned a matrix of unexpected size.");
            }

            result[r++] = row.EnumerateArray()
                .Select(x => x.ValueKind == JsonValueKind.Null ? (double?)null : x.GetDouble())
                .ToArray();
        }

        return result;
    }

    /// <summary>Повертає null лише для коду <paramref name="noResultCode"/> (відповідь 200 з code != Ok).</summary>
    private async Task<JsonDocument?> GetJsonAsync(string url, string? noResultCode, CancellationToken cancellationToken)
    {
        try
        {
            using var response = await http.GetAsync(url, cancellationToken);
            // OSRM повертає 400 разом із JSON {"code": "NoRoute"/"InvalidQuery"/...}.
            var document = await JsonDocument.ParseAsync(
                await response.Content.ReadAsStreamAsync(cancellationToken), cancellationToken: cancellationToken);
            var code = document.RootElement.TryGetProperty("code", out var c) ? c.GetString() : null;

            if (code == "Ok")
            {
                return document;
            }

            document.Dispose();
            if (noResultCode is not null && code == noResultCode)
            {
                return null;
            }

            throw new RoutingUnavailableException($"OSRM responded with code '{code}' (HTTP {(int)response.StatusCode}).");
        }
        catch (HttpRequestException ex)
        {
            throw new RoutingUnavailableException("OSRM is unreachable.", ex);
        }
        catch (TaskCanceledException ex) when (!cancellationToken.IsCancellationRequested)
        {
            throw new RoutingUnavailableException("OSRM request timed out.", ex);
        }
        catch (JsonException ex)
        {
            throw new RoutingUnavailableException("OSRM returned an invalid response.", ex);
        }
    }
}
