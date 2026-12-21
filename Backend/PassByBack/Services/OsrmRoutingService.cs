using System.Globalization;
using System.Text.Json;

namespace PassByBack.Services;

public readonly record struct RoutePoint(double Latitude, double Longitude);

public sealed class RoutingException(int statusCode, string code) : Exception(code)
{
    public int StatusCode { get; } = statusCode;
    public string Code { get; } = code;
}

public interface IRoutingService
{
    Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken);
}

public sealed class OsrmRoutingService(HttpClient client, IConfiguration configuration) : IRoutingService
{
    private readonly SemaphoreSlim _slots = new(4, 4);
    public async Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken)
    {
        if (points.Count < 2 || points.Any(p => !double.IsFinite(p.Latitude) || !double.IsFinite(p.Longitude) ||
            p.Latitude is < -90 or > 90 || p.Longitude is < -180 or > 180))
            throw new RoutingException(422, "invalid_route_points");

        var configured = configuration["Routing:BaseUrl"];
        if (!Uri.TryCreate(configured, UriKind.Absolute, out var address) ||
            address.Scheme is not ("http" or "https") || !string.IsNullOrEmpty(address.UserInfo) ||
            !string.IsNullOrEmpty(address.Query) || !string.IsNullOrEmpty(address.Fragment))
            throw new RoutingException(503, "routing_not_configured");
        var bearerToken = configuration["Routing:BearerToken"];
        if (!string.IsNullOrEmpty(bearerToken) && address.Scheme != "https" && !address.IsLoopback)
            throw new RoutingException(503, "routing_not_configured");

        var snapSetting = configuration["Routing:MaxSnapDistanceMeters"];
        var maxSnap = 1000d;
        if (snapSetting is not null &&
            (!double.TryParse(snapSetting, NumberStyles.Float, CultureInfo.InvariantCulture, out maxSnap) ||
             !double.IsFinite(maxSnap) || maxSnap <= 0))
            throw new RoutingException(503, "routing_not_configured");

        var coordinates = string.Join(';', points.Select(p =>
            p.Longitude.ToString("R", CultureInfo.InvariantCulture) + "," +
            p.Latitude.ToString("R", CultureInfo.InvariantCulture)));
        var radiuses = string.Join(';', Enumerable.Repeat(maxSnap.ToString("R", CultureInfo.InvariantCulture), points.Count));
        var url = address.AbsoluteUri.TrimEnd('/') + "/route/v1/driving/" + coordinates + "?overview=false&steps=false&radiuses=" + radiuses;
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(15));
        var acquired = false;
        try
        {
            await _slots.WaitAsync(timeout.Token);
            acquired = true;
            using var request = new HttpRequestMessage(HttpMethod.Get, url);
            if (!string.IsNullOrEmpty(bearerToken))
                request.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", bearerToken);
            using var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token);
            if ((int)response.StatusCode >= 500 || response.StatusCode == System.Net.HttpStatusCode.TooManyRequests)
                throw new RoutingException(503, "routing_unavailable");
            // OSRM reports NoRoute as an error response with a structured body.
            await using var body = await response.Content.ReadAsStreamAsync(timeout.Token);
            using var json = await JsonDocument.ParseAsync(body, cancellationToken: timeout.Token);
            var root = json.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("code", out var code) || code.ValueKind != JsonValueKind.String)
                throw new RoutingException(502, "routing_invalid_response");
            if ((response.IsSuccessStatusCode || response.StatusCode == System.Net.HttpStatusCode.BadRequest) && code.GetString() == "NoRoute") return null;
            if ((response.IsSuccessStatusCode || response.StatusCode == System.Net.HttpStatusCode.BadRequest) && code.GetString() == "NoSegment") throw new RoutingException(422, "routing_no_segment");
            if (!response.IsSuccessStatusCode || code.GetString() != "Ok" ||
                !root.TryGetProperty("routes", out var routes) || routes.ValueKind != JsonValueKind.Array || routes.GetArrayLength() == 0 ||
                routes[0].ValueKind != JsonValueKind.Object || !routes[0].TryGetProperty("duration", out var value) || value.ValueKind != JsonValueKind.Number || !value.TryGetDouble(out var duration) ||
                !double.IsFinite(duration) || duration < 0)
                throw new RoutingException(502, "routing_invalid_response");
            if (!root.TryGetProperty("waypoints", out var waypoints) || waypoints.ValueKind != JsonValueKind.Array || waypoints.GetArrayLength() != points.Count)
                throw new RoutingException(502, "routing_invalid_response");
            foreach (var waypoint in waypoints.EnumerateArray())
            {
                if (waypoint.ValueKind != JsonValueKind.Object || !waypoint.TryGetProperty("distance", out var distance) ||
                    distance.ValueKind != JsonValueKind.Number || !distance.TryGetDouble(out var meters) || !double.IsFinite(meters) || meters < 0)
                    throw new RoutingException(502, "routing_invalid_response");
                if (meters > maxSnap) throw new RoutingException(422, "routing_snap_too_far");
            }
            return duration;
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new RoutingException(504, "routing_timeout");
        }
        catch (HttpRequestException) { throw new RoutingException(503, "routing_unavailable"); }
        catch (FormatException) { throw new RoutingException(503, "routing_not_configured"); }
        catch (JsonException) { throw new RoutingException(502, "routing_invalid_response"); }
        finally { if (acquired) _slots.Release(); }
    }
}
