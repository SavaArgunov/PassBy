using System.ComponentModel.DataAnnotations;
using System.Globalization;
using System.Net;
using Microsoft.Extensions.Options;
using PassByBack.Models.DelivererOrders;
using PassByBack.Models.Search;
using PassByBack.Services.Routing;
using PassByBack.Services.Search;

// Executable regression suite: exits nonzero on any failure. Never connects to a database or to OSRM.
var checks = 0;
void Check(bool condition, string message)
{
    checks++;
    if (!condition) throw new InvalidOperationException(message);
}

// ---------- OSRM client ----------
var requests = new List<string>();
HttpResponseMessage Json(HttpStatusCode status, string body) =>
    new(status) { Content = new StringContent(body, System.Text.Encoding.UTF8, "application/json") };

OsrmRouteProvider Provider(Func<HttpRequestMessage, HttpResponseMessage> respond) => new(
    new HttpClient(new StubHandler(request => { requests.Add(request.RequestUri!.PathAndQuery); return respond(request); }))
    { BaseAddress = new Uri("http://osrm.test/") },
    Options.Create(new RoutingOptions()));

var matrixProvider = Provider(_ => Json(HttpStatusCode.OK,
    """{"code":"Ok","durations":[[0,120.5],[null,0]],"distances":[[0,1500],[null,0]]}"""));
var matrix = await matrixProvider.GetMatrixAsync(
    [new GeoPoint(50.45, 30.52), new GeoPoint(49.99, 36.23)],
    [new GeoPoint(48.5, 35.0), new GeoPoint(48.4, 35.1)],
    CancellationToken.None);
Check(requests[^1] == "/table/v1/driving/30.52,50.45;36.23,49.99;35,48.5;35.1,48.4" +
    "?sources=0;1&destinations=2;3&annotations=duration,distance",
    "Table URL uses lon,lat order, indexes and annotations: " + requests[^1]);
Check(matrix.DurationsSeconds[0][1] == 120.5 && matrix.DurationsSeconds[1][0] is null &&
      matrix.DistancesMeters[0][1] == 1500, "Table is parsed with null for unreachable pairs");

var noRoute = await Provider(_ => Json(HttpStatusCode.BadRequest, """{"code":"NoRoute","message":"x"}"""))
    .GetRouteAsync([new GeoPoint(1, 2), new GeoPoint(3, 4)], CancellationToken.None);
Check(noRoute is null, "NoRoute gives null route");

var route = await Provider(_ => Json(HttpStatusCode.OK,
        """{"code":"Ok","routes":[{"duration":300.2,"distance":4200.5}]}"""))
    .GetRouteAsync([new GeoPoint(1.5, 2.5), new GeoPoint(3, 4), new GeoPoint(5, 6)], CancellationToken.None);
Check(route == new RouteResult(300.2, 4200.5), "Route duration and distance");
Check(requests[^1] == "/route/v1/driving/2.5,1.5;4,3;6,5?overview=false&steps=false&alternatives=false",
    "Route URL: " + requests[^1]);

async Task<bool> Unavailable(Func<HttpRequestMessage, HttpResponseMessage> respond)
{
    try
    {
        await Provider(respond).GetMatrixAsync([new GeoPoint(1, 1)], [new GeoPoint(2, 2)], CancellationToken.None);
        return false;
    }
    catch (RoutingUnavailableException) { return true; }
}
Check(await Unavailable(_ => Json(HttpStatusCode.BadRequest, """{"code":"InvalidQuery"}""")), "OSRM error code");
Check(await Unavailable(_ => throw new HttpRequestException("down")), "Unreachable OSRM");
Check(await Unavailable(_ => new HttpResponseMessage(HttpStatusCode.BadGateway) { Content = new StringContent("<html>") }),
    "Non-JSON response");
Check(await Unavailable(_ => Json(HttpStatusCode.OK, """{"code":"Ok","durations":[[1,2]],"distances":[[1,2]]}""")),
    "Unexpected matrix size");
Console.WriteLine("PASS: OSRM client");

// ---------- Route incompatibility weight ----------
// Умовна «дорожня мережа»: час = манхеттенська відстань × 60 с, відстань = × 1000 м; точки (0,0) → (10,0) — маршрут кур'єра.
var grid = new GridRouteProvider();
var calculator = new RouteIncompatibilityCalculator(grid, Options.Create(new RoutingOptions { MatrixChunkSize = 2 }));
GeoPoint P(double lat, double lon) => new(lat, lon);

var a = P(0, 0);
var d = P(0, 10);
var cases = new List<RouteCase>
{
    new(1, a, d, P(0, 3), P(0, 7)),     // по дорозі: вага 0
    new(2, a, d, P(2, 3), P(2, 7)),     // 5+4+5−10 = +4 → 240 с
    new(3, a, d, P(0, 12), P(0, 15)),   // за кінцевою точкою: 12+3+5−10 = +10 → 600 с
    new(4, a, d, P(99, 99), P(0, 5)),   // недосяжна точка забору
    new(5, a, d, P(0, 5), P(0, 5)),     // збіг забору й вручення: вага 0
};
var weights = await calculator.CalculateAsync(cases, CancellationToken.None);
Check(weights.Count == 4 && !weights.ContainsKey(4), "Unreachable candidates are excluded");
Check(weights[1].Weight == 0 && weights[1].ExtraDistanceMeters == 0, "On-route parcel has zero weight");
Check(weights[2].Weight == 240 && weights[2].ExtraDistanceMeters == 4000, "Detour weight is extra seconds: " + weights[2].Weight);
Check(weights[3].Weight == 600, "Parcel beyond the destination: " + weights[3].Weight);
Check(weights[2].OriginalDurationSeconds == 600 && weights[2].WithParcelDurationSeconds == 840,
    "Original and with-parcel durations");
Check(weights[5].Weight == 0, "Pickup equals delivery");

// Тріугольна нерівність порушена даними — вага не стає від'ємною.
var shortcut = new GridRouteProvider { Discount = 1000 };
var clamped = await new RouteIncompatibilityCalculator(shortcut, Options.Create(new RoutingOptions()))
    .CalculateAsync([new RouteCase(1, a, d, P(0, 3), P(0, 7))], CancellationToken.None);
Check(clamped[1].Weight == 0, "Weight never negative");

// Власний маршрут кур'єра не прокладається — результатів немає.
var none = await calculator.CalculateAsync([new RouteCase(1, P(99, 99), d, P(0, 3), P(0, 7))], CancellationToken.None);
Check(none.Count == 0, "No result without a courier route");
Console.WriteLine("PASS: route incompatibility weight");

// ---------- Request contract ----------
IList<ValidationResult> Validate(object model)
{
    var results = new List<ValidationResult>();
    Validator.TryValidateObject(model, new ValidationContext(model), results, true);
    return results;
}
bool Invalid(object model, string member) => Validate(model).Any(x => x.MemberNames.Contains(member));

Check(Validate(new DelivererOrderSearchRequest()).Count == 0, "Legacy request without parameters is valid");
Check(Validate(new DelivererOrderSearchRequest { Weight = 5, SortBy = "rewardAsc" }).Count == 0, "Legacy request unchanged");
Check(Invalid(new DelivererOrderSearchRequest { UseWeight = false }, "UseWeight"), "Use flags need RequesterOrderId");
Check(Invalid(new DelivererOrderSearchRequest { SortBy = "routeCompatibility" }, "SortBy"), "routeCompatibility needs RequesterOrderId");
Check(Validate(new DelivererOrderSearchRequest { RequesterOrderId = 7, UseWeight = false, UseRoute = true,
    MaxExtraTimeMinutes = 30, SortBy = "routeCompatibility" }).Count == 0, "Order-mode request is valid");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7, Weight = 5 }, "Weight"), "Direct values rejected in order mode");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7, MinReward = 5 }, "MinReward"), "Direct reward rejected in order mode");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7, SortBy = "rewardAsc" }, "SortBy"), "Legacy sort rejected in order mode");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7, MaxExtraTimeMinutes = -1 }, "MaxExtraTimeMinutes"), "Negative time");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7, MaxExtraDistanceMeters = double.NaN }, "MaxExtraDistanceMeters"), "NaN distance");
Check(Invalid(new DelivererOrderSearchRequest { RequesterOrderId = 7,
    DepartureFrom = DateTimeOffset.UtcNow.AddHours(1), DepartureTo = DateTimeOffset.UtcNow }, "DepartureFrom"), "Departure interval");
Check(Invalid(new RequesterOrderSearchRequest(), "DelivererOrderId"), "DelivererOrderId is required");
Check(Validate(new RequesterOrderSearchRequest { DelivererOrderId = 3, UseHeight = false }).Count == 0, "Requester search request");
Check(Invalid(new RequesterOrderSearchRequest { DelivererOrderId = 3, SortBy = "rewardAsc" }, "SortBy"), "Requester sort");
Console.WriteLine("PASS: request contract");

// ---------- Search context ----------
var context = CompatibleSearchContext.Create("Deliverer", 5, 9,
    new RequesterOrderSearchRequest { DelivererOrderId = 5, UsePrice = false, MaxExtraTimeMinutes = 30 },
    null, null, a, d);
Check(context is { UseWeight: true, UseLength: true, UseDepth: true, UseHeight: true, UsePrice: false, UseRoute: true } &&
      context.MaxExtraDistanceMeters == 25000 && context.MaxExtraDurationSeconds == 1800,
    "Default context uses every parameter except those switched off");
var response = context.ToResponse();
Check(response.OrderId == 5 && response.MaxExtraTimeMinutes == 30 && !response.UsePrice, "Context response");
var off = CompatibleSearchContext.Create("Deliverer", 5, 9,
    new RequesterOrderSearchRequest { DelivererOrderId = 5, UseRoute = false, MaxExtraTimeMinutes = 30 }, null, null, a, d)
    .ToResponse();
Check(off.MaxExtraDistanceMeters is null && off.MaxExtraTimeMinutes is null, "Route limits are not reported when route is off");
Console.WriteLine("PASS: search context");

Console.WriteLine($"PASS: {checks} assertions");

sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> respond) : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        => Task.FromResult(respond(request));
}

/// <summary>Час = манхеттенська відстань між (lat, lon) × 60 с, відстань × 1000 м; точки з lat ≥ 90 недосяжні.</summary>
sealed class GridRouteProvider : IRouteProvider
{
    public double Discount { get; init; }

    public Task<RouteResult?> GetRouteAsync(IReadOnlyList<GeoPoint> waypoints, CancellationToken ct)
        => throw new NotSupportedException();

    public Task<RouteMatrix> GetMatrixAsync(
        IReadOnlyList<GeoPoint> sources, IReadOnlyList<GeoPoint> destinations, CancellationToken ct)
    {
        double? Time(GeoPoint x, GeoPoint y) => x.Latitude >= 90 || y.Latitude >= 90 ? null
            : Math.Max(0, (Math.Abs(x.Latitude - y.Latitude) + Math.Abs(x.Longitude - y.Longitude) - Discount)) * 60;
        double? Meters(GeoPoint x, GeoPoint y) => Time(x, y) / 60 * 1000;
        return Task.FromResult(new RouteMatrix(
            sources.Select(s => destinations.Select(t => Time(s, t)).ToArray()).ToArray(),
            sources.Select(s => destinations.Select(t => Meters(s, t)).ToArray()).ToArray()));
    }
}
