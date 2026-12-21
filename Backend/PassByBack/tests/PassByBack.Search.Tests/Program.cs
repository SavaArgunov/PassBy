using System.Data.Common;
using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text.Json;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Microsoft.IdentityModel.Tokens;
using NetTopologySuite.Geometries;
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.Data;
using PassByBack.Models.DelivererOrders;
using PassByBack.Models.Views;
using PassByBack.Services;

// By default this suite never connects to a database. The live check requires explicit opt-in.
var checks = 0;
var now = DateTime.UtcNow;
var dbOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseInMemoryDatabase(Guid.NewGuid().ToString()).Options;
var key = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32));
var builder = WebApplication.CreateBuilder(new WebApplicationOptions
{
    EnvironmentName = "Testing",
    ApplicationName = typeof(DelivererOrderSearchController).Assembly.FullName
});
builder.Logging.ClearProviders();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Services.AddControllers().AddApplicationPart(typeof(DelivererOrderSearchController).Assembly);
builder.Services.AddSwaggerGen(options => { options.OperationFilter<StatisticsOperationFilter>(); options.OperationFilter<CompatibleSearchOperationFilter>(); });
builder.Services.AddScoped<AppDbContext>(_ => new SearchTestDbContext(dbOptions));
builder.Services.AddScoped<DelivererOrderService>();
builder.Services.AddScoped<UserStatisticsService>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options =>
{
    options.MapInboundClaims = false;
    options.EventsType = typeof(AccountJwtBearerEvents);
    options.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true, ValidIssuer = "search-tests",
        ValidateAudience = true, ValidAudience = "search-tests",
        ValidateIssuerSigningKey = true, IssuerSigningKey = key,
        ValidateLifetime = true, ClockSkew = TimeSpan.Zero
    };
});
builder.Services.AddRoleAuthorization();
builder.Services.AddSingleton<IRoleStore, SearchTestRoleStore>();
await using var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapControllers();
await app.StartAsync();
using var client = new HttpClient
{
    BaseAddress = new Uri(app.Services.GetRequiredService<IServer>()
        .Features.Get<IServerAddressesFeature>()!.Addresses.Single())
};

DelivererIntentDetails Order(long id) => new()
{
    DelivererIntentId = id,
    AuthorDelivererUserId = id + 2000,
    StartingCoordinates = new Point(35, 48) { SRID = 4326 },
    EndCoordinates = new Point(36, 49) { SRID = 4326 },
    CreatedAtUtc = now.AddMinutes(id),
    DepartureTimeAtUtc = now.AddDays(1),
    OrderStatusCode = "Published",
    IsAvailableAsTarget = true
};

async Task Seed(params DelivererIntentDetails[] orders)
{
    await using var db = new SearchTestDbContext(dbOptions);
    await db.Database.EnsureDeletedAsync();
    db.DelivererIntentDetails.AddRange(orders);
    await db.SaveChangesAsync();
}

string Token(string subject, bool expired = false)
{
    return new JwtSecurityTokenHandler().WriteToken(new JwtSecurityToken(
        issuer: "search-tests", audience: "search-tests",
        claims: new[] { new Claim("sub", subject) },
        expires: DateTime.UtcNow.AddMinutes(expired ? -10 : 10),
        signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256)));
}

void Check(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
    checks++;
}

async Task<JsonDocument> Get(string query = "", HttpStatusCode status = HttpStatusCode.OK,
    string? subject = "1000", bool expired = false)
{
    using var request = new HttpRequestMessage(HttpMethod.Get, "/api/deliverer/orders/search" + query);
    if (subject is not null)
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(subject, expired));
    using var response = await client.SendAsync(request);
    var body = await response.Content.ReadAsStringAsync();
    Check(response.StatusCode == status, $"{query}: expected {status}, got {response.StatusCode}: {body}");
    // 401/403 responses have no JSON body.
    return JsonDocument.Parse(string.IsNullOrEmpty(body) ? "{}" : body);
}

async Task Ids(string query, params long[] expected)
{
    using var result = await Get(query);
    var actual = result.RootElement.GetProperty("items").EnumerateArray()
        .Select(x => x.GetProperty("delivererIntentId").GetInt64()).ToArray();
    Check(actual.SequenceEqual(expected),
        $"{query}: expected [{string.Join(",", expected)}], got [{string.Join(",", actual)}]");
}

// Existing response, default ordering, availability and ownership.
var first = Order(1);
var second = Order(2);
second.CreatedAtUtc = first.CreatedAtUtc;
var own = Order(3); own.AuthorDelivererUserId = 1000;
var unavailable = Order(4); unavailable.IsAvailableAsTarget = false;
var unknownAvailability = Order(5); unknownAvailability.IsAvailableAsTarget = null;
await Seed(first, second, own, unavailable, unknownAvailability);
await Ids("", 2, 1);
using (var result = await Get())
{
    var root = result.RootElement;
    Check(root.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(
        new[] { "hasMore", "items", "page", "pageSize" }), "Response envelope changed");
    Check(root.GetProperty("page").GetInt32() == 1 && root.GetProperty("pageSize").GetInt32() == 20,
        "Pagination defaults changed");
    Check(!root.GetProperty("hasMore").GetBoolean(), "Default hasMore");
    var item = root.GetProperty("items")[0];
    Check(item.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[]
    {
        "authorDelivererUserId", "availableMaxDepth", "availableMaxHeight", "availableMaxLength", "availableMaxWeight",
        "delivererIntentId", "departureTimeAtUtc", "endLatitude", "endLongitude",
        "maxRewardReceived", "minRewardReceived", "startLatitude", "startLongitude"
    }), "Response item changed");
    Check(item.GetProperty("authorDelivererUserId").GetInt64() == second.AuthorDelivererUserId,
        "Search returns the courier profile user ID");
    Check(item.GetProperty("availableMaxWeight").ValueKind == JsonValueKind.Null, "NULL response changed");
    Check(item.GetProperty("departureTimeAtUtc").GetString()!.EndsWith('Z'), "Response UTC");
    Check(item.GetProperty("startLatitude").GetDouble() == 48 &&
          item.GetProperty("startLongitude").GetDouble() == 35, "Coordinate axes");
}
// JWT validation and actual production role policy/events; role data comes from a test store.
foreach (var subject in new[] { null, "1002", "1005", "not-a-user", "-1" })
    using (await Get(status: HttpStatusCode.Unauthorized, subject: subject)) { }
using (await Get(status: HttpStatusCode.Unauthorized, expired: true)) { }
foreach (var subject in new[] { "1001", "1003" })
    using (await Get(status: HttpStatusCode.Forbidden, subject: subject)) { }
using (await Get(subject: "1004")) { } // Both roles are allowed.
Console.WriteLine("PASS: response compatibility and access restrictions");

// Every capacity filter, including equality, absent restrictions and direct axis comparison.
foreach (var field in new[] { "Weight", "Length", "Depth", "Height" })
{
    var small = Order(1); var equal = Order(2); var larger = Order(3); var unlimited = Order(4);
    var property = typeof(DelivererIntentDetails).GetProperty("AvailableMax" + field)!;
    property.SetValue(small, 9.999m);
    property.SetValue(equal, 10m);
    property.SetValue(larger, 10.001m);
    await Seed(small, equal, larger, unlimited);
    await Ids("?" + field.ToLowerInvariant() + "=10", 4, 3, 2);
    await Ids("", 4, 3, 2, 1);
}
var axes = Order(1); axes.AvailableMaxLength = 5; axes.AvailableMaxDepth = 20;
await Seed(axes);
await Ids("?length=10&depth=5");
Console.WriteLine("PASS: individual capacity filters, NULL and boundaries");

// Closed interval overlap, open bounds, negotiable and zero price.
var range = Order(1); range.MinRewardReceived = 100; range.MaxRewardReceived = 200;
var openLower = Order(2); openLower.MaxRewardReceived = 100;
var openUpper = Order(3); openUpper.MinRewardReceived = 200;
var negotiable = Order(4);
var free = Order(5); free.MinRewardReceived = 0; free.MaxRewardReceived = 0;
await Seed(range, openLower, openUpper, negotiable, free);
await Ids("?minReward=200", 4, 3, 1);
await Ids("?maxReward=100", 5, 4, 2, 1);
await Ids("?minReward=150&maxReward=250", 4, 3, 1);
await Ids("?minReward=100&maxReward=100", 4, 2, 1);
await Ids("?minReward=0&maxReward=0", 5, 4, 2);
await Ids("?minReward=201&maxReward=299", 4, 3);
await Ids("?maxReward=99", 5, 4, 2);
await Ids("?minReward=201", 4, 3);
Console.WriteLine("PASS: reward overlap, inclusive/open bounds and zero");

// Dates normalize offset, retain seven fractional digits and use inclusive boundaries.
var instant = DateTime.Parse("2026-12-01T10:00:00.1234567Z", CultureInfo.InvariantCulture,
    DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal);
first = Order(1); first.DepartureTimeAtUtc = instant.AddTicks(-1);
second = Order(2); second.DepartureTimeAtUtc = instant;
var third = Order(3); third.DepartureTimeAtUtc = instant.AddTicks(1);
await Seed(first, second, third);
const string utc = "2026-12-01T10:00:00.1234567Z";
const string offset = "2026-12-01T12:00:00.1234567%2B02:00";
await Ids("?departureFrom=" + utc, 3, 2);
await Ids("?departureTo=" + offset, 2, 1);
await Ids("?departureFrom=" + utc + "&departureTo=" + offset, 2);
await Ids("?departureFrom=" + utc + "&departureTo=2026-12-01T05:00:00.1234567-05:00", 2);
await Ids("?departureFrom=2026-12-01T12:00%2B02:00", 3, 2, 1);
Console.WriteLine("PASS: dates, offsets, tick precision and inclusive bounds");

// Sorting: NULL last both ways, ID ties, all future before any past.
first = Order(1); first.MinRewardReceived = 10;
second = Order(2); second.MinRewardReceived = 10;
third = Order(3); third.MinRewardReceived = 20;
var fourth = Order(4); var fifth = Order(5);
await Seed(first, second, third, fourth, fifth);
await Ids("?sortBy=rewardAsc", 2, 1, 3, 5, 4);
await Ids("?sortBy=rewardDesc", 3, 2, 1, 5, 4);
first.DepartureTimeAtUtc = now.AddHours(-2);
second.DepartureTimeAtUtc = now.AddHours(2);
third.DepartureTimeAtUtc = now.AddHours(1);
fourth.DepartureTimeAtUtc = now.AddHours(-1);
fifth.DepartureTimeAtUtc = third.DepartureTimeAtUtc;
await Seed(first, second, third, fourth, fifth);
await Ids("?sortBy=departureSoonest", 5, 3, 2, 4, 1);
Console.WriteLine("PASS: sorting, NULL placement and deterministic ID ties");

// All filters AND, with pagination/hasMore applied to the final matching set.
var matches = Enumerable.Range(1, 5).Select(i => Order(i)).ToArray();
foreach (var order in matches)
{
    order.AvailableMaxWeight = 10; order.AvailableMaxLength = 20;
    order.AvailableMaxDepth = 30; order.AvailableMaxHeight = 40;
    order.MinRewardReceived = 50; order.MaxRewardReceived = 100;
    order.DepartureTimeAtUtc = instant;
}
matches[4].AvailableMaxWeight = 1;
await Seed(matches);
var allFilters = "?weight=10&length=20&depth=30&height=40&minReward=50&maxReward=100" +
    "&departureFrom=" + utc + "&departureTo=" + offset;
await Ids(allFilters + "&pageSize=2", 4, 3);
await Ids(allFilters + "&pageSize=2&page=2", 2, 1);
await Ids(allFilters + "&pageSize=2&page=3");
foreach (var (page, more) in new[] { (1, true), (2, false), (3, false) })
{
    using var result = await Get(allFilters + $"&pageSize=2&page={page}");
    Check(result.RootElement.GetProperty("hasMore").GetBoolean() == more, "Filtered hasMore");
}
foreach (var field in new[] { "weight=11", "length=21", "depth=31", "height=41", "minReward=101" })
    await Ids("?" + field);
await Seed();
await Ids("");
Console.WriteLine("PASS: filter combinations and pagination after filtering");

// Invalid input must be rejected by MVC before querying the database.
var invalid = new List<string>
{
    "initiatorOrderId=0", "useWeight=true", "initiatorOrderId=264&weight=10", "initiatorOrderId=264&sortBy=rewardAsc",
    "page=0", "page=-1", "page=1000001", "page=2147483648", "pageSize=0", "pageSize=101",
    "page=null", "pageSize=abc", "minReward=-0.01", "maxReward=-1",
    "minReward=10&maxReward=9", "minReward=10000000000000000", "maxReward=0.001",
    "minReward=null", "weight=null", "weight=abc", "weight=NaN",
    "minReward=0.001", "maxReward=10000000000000000",
    "weight=79228162514264337593543950336",
    "sortBy=unknown", "sortBy=RewardAsc", "sortBy=null", "sortBy=", "sortBy=%20",
    "sortBy=rewardAsc%3BDROP%20TABLE%20DelivererIntent"
};
foreach (var field in new[] { "weight", "length", "depth", "height" })
    foreach (var value in new[] { "0", "-0.001", "1000000000", "0.0001" })
        invalid.Add(field + "=" + value);
foreach (var field in new[] { "departureFrom", "departureTo" })
    foreach (var value in new[]
    {
        "", "null", "2026-12-01", "2026-12-01T10:00:00", "2026-02-30T10:00:00Z",
        "2026-12-01T10:00:00.12345678Z", "2026-12-01T10:00:00%2B15:00",
        "0001-01-01T00:00:00%2B01:00", "2026-12-01%2010:00:00Z",
        "2026-12-01T10:00:00+02:00"
    })
        invalid.Add(field + "=" + value);
invalid.Add("departureFrom=2026-12-01T10:00:01Z&departureTo=2026-12-01T10:00:00Z");
invalid.Add("departureFrom=2026-12-01T10:00:00Z&departureTo=2026-12-01T11:00:00%2B02:00");
invalid.Add("departureFrom=2026-12-01T10:00:00Z&departureFrom=2026-12-02T10:00:00Z");
foreach (var query in invalid)
{
    using var result = await Get("?" + query, HttpStatusCode.BadRequest);
    Check(result.RootElement.GetProperty("errors").EnumerateObject().Any(), "Expected ValidationProblemDetails");
}
using (await Get("?weight=0.001&length=999999999.999&depth=1.0000&height=1" +
    "&minReward=0&maxReward=9999999999999999.99&page=1000000&pageSize=100")) { }
Console.WriteLine("PASS: invalid inputs, decimal limits, pagination limits and error format");

// Ensure the new DTO/binder also exposes the expected public query names in Swagger.
using (var swaggerScope = app.Services.CreateScope())
{
    var swagger = swaggerScope.ServiceProvider.GetRequiredService<Swashbuckle.AspNetCore.Swagger.ISwaggerProvider>()
        .GetSwagger("v1");
    var operation = swagger.Paths["/api/deliverer/orders/search"]
        .Operations[Microsoft.OpenApi.Models.OperationType.Get];
    Check(operation.Parameters.Count == 17, "Swagger search parameter count");
    foreach (var name in new[] { "page", "pageSize", "departureFrom", "departureTo",
        "weight", "length", "depth", "height", "minReward", "maxReward", "sortBy" })
        Check(operation.Parameters.Any(p => string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase) &&
            !p.Required && p.In == Microsoft.OpenApi.Models.ParameterLocation.Query),
            "Swagger optional query parameter: " + name);
    Check(operation.Security.Count == 1 && operation.Responses["200"].Content["application/json"].Schema.OneOf.Count == 2,
        "Swagger describes both existing and order-based search results");
    Check(swagger.Paths.ContainsKey("/api/requester/orders/search") &&
          swagger.Paths.ContainsKey("/api/requester/orders/search/{targetId}") &&
          swagger.Paths.ContainsKey("/api/deliverer/orders/search/{targetId}"), "Swagger exposes both searches and details");
    var statsOperation = swagger.Paths["/api/statistics/me"].Operations[Microsoft.OpenApi.Models.OperationType.Get];
    Check(statsOperation.Security.Count == 1, "Statistics Swagger bearer authentication");
    Check(statsOperation.Responses["200"].Content["application/json"].Examples.Count == 2,
        "Statistics Swagger success and new user examples");
    Check(statsOperation.Responses.ContainsKey("401") && statsOperation.Responses.ContainsKey("500"),
        "Statistics Swagger error responses");
    var geographyOperation = swagger.Paths["/api/statistics/me/geography"].Operations[Microsoft.OpenApi.Models.OperationType.Get];
    Check(geographyOperation.Security.Count == 1 &&
        geographyOperation.Responses["200"].Content["application/json"].Examples.Count == 2,
        "Geography Swagger authorization and examples");
}
Console.WriteLine("PASS: Swagger query contract");

// SQL Server translation and parameters, using interceptors to prevent all network/DB access.
var capture = new SearchSqlCapture();
var sqlOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=unused.invalid;Database=SearchTests;Integrated Security=true",
        sql => sql.UseNetTopologySuite())
    .AddInterceptors(new SuppressSearchConnection(), capture).Options;
await using (var sqlDb = new AppDbContext(sqlOptions))
{
    var service = new DelivererOrderService(sqlDb);
    foreach (var sort in new string?[] { null, "rewardAsc", "rewardDesc", "departureSoonest" })
    {
        var filters = new DelivererOrderSearchRequest
        {
            DepartureFrom = new DateTimeOffset(instant),
            DepartureTo = new DateTimeOffset(instant.AddHours(1)),
            Weight = 1.234m, Length = 2.345m, Depth = 3.456m, Height = 4.567m,
            MinReward = 12.34m, MaxReward = 56.78m, SortBy = sort
        };
        try
        {
            await service.SearchAsync(1000, 2, 7, filters);
            throw new InvalidOperationException("SQL capture was not reached");
        }
        catch (CapturedSearchSqlException) { }
        var sql = capture.Sql!;
        Check(sql.Contains("[dbo].[vDelivererIntentDetails]"), "CURRENT view");
        Check(!sql.Contains("SYSTEM_TIME") && !sql.Contains("History"), "No history query");
        var where = sql.IndexOf("WHERE", StringComparison.Ordinal);
        var orderBy = sql.IndexOf("ORDER BY", StringComparison.Ordinal);
        var pagination = sql.IndexOf("OFFSET", StringComparison.Ordinal);
        Check(where >= 0 && orderBy > where && pagination > orderBy, "SQL filtering/sort before pagination");
        Check(sql.Contains("[isAvailableAsTarget]") && sql.Contains("[authorDelivererUserId] <>"),
            "SQL availability and ownership");
        foreach (var column in new[] { "availableMaxWeight", "availableMaxLength", "availableMaxDepth",
            "availableMaxHeight", "maxRewardReceived", "minRewardReceived" })
            Check(sql[where..orderBy].Contains($"[{column}] IS NULL"), "SQL NULL filter: " + column);
        foreach (var value in new decimal[] { 1.234m, 2.345m, 3.456m, 4.567m, 12.34m, 56.78m })
            Check(capture.Parameters.Any(p => Equals(p.Value, value)), "Parameterized decimal");
        Check(capture.Parameters.Any(p => Equals(p.Value, instant)), "Parameterized UTC date");
        Check(capture.Parameters.Any(p => Equals(p.Value, 7)) &&
              capture.Parameters.Any(p => Equals(p.Value, 8)), "Parameterized skip/fetch pageSize+1");
        Check(sql[orderBy..pagination].Contains("[delivererIntentId] DESC"), "SQL ID tie-break");
        foreach (var parameter in capture.Parameters.Where(p => p.Value is decimal))
            Check(parameter.Precision == (parameter.Scale == 3 ? 12 : 18) &&
                  parameter.Scale is 2 or 3, "SQL decimal precision/scale");
        if (sort == "departureSoonest")
            Check(capture.Parameters.Count(p => p.Value is DateTime dt && dt != instant &&
                dt != instant.AddHours(1)) == 1, "One nowUtc parameter");
        if (sort is "rewardAsc" or "rewardDesc")
            Check(sql[orderBy..pagination].Contains("CASE"), "SQL NULL-last sort");
    }
}
Console.WriteLine("PASS: SQL Server translation, parameters, precision and pagination");

await using (var db = new SearchTestDbContext(dbOptions))
{
    db.UserActivityStatistics.AddRange(
        new UserActivityStatistics { UserId = 1000, RoleCode = "All", TotalInteractionCount = 5,
            MutualInteractionCount = 3, UniqueCounterpartyCount = 2, TotalDealCount = 3,
            FulfilledDealCount = 1, FailedDealCount = 1, DealSuccessRatePercent = 50m,
            DelivererInteractionCount = 3, DeliveryRequesterInteractionCount = 2,
            MostPopularRoleCode = "Deliverer", IsRolePopularityTied = false },
        new UserActivityStatistics { UserId = 1001, RoleCode = "All", IsRolePopularityTied = false },
        new UserActivityStatistics { UserId = 1004, RoleCode = "All", TotalInteractionCount = 2,
            DelivererInteractionCount = 1, DeliveryRequesterInteractionCount = 1, IsRolePopularityTied = true },
        new UserActivityStatistics { UserId = 1000, RoleCode = "Deliverer", TotalInteractionCount = 99 });
    await db.SaveChangesAsync();
}

async Task<(HttpStatusCode status, string body)> GetStatistics(string? subject, string query = "")
{
    using var request = new HttpRequestMessage(HttpMethod.Get, "/api/statistics/me" + query);
    if (subject is not null)
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(subject));
    using var response = await client.SendAsync(request);
    return (response.StatusCode, await response.Content.ReadAsStringAsync());
}

var noAuthStatistics = await GetStatistics(null);
Check(noAuthStatistics.status == HttpStatusCode.Unauthorized, "Statistics require authentication");
var ownStatistics = await GetStatistics("1000", "?userId=1001");
Check(ownStatistics.status == HttpStatusCode.OK, "Statistics request succeeded");
using (var json = JsonDocument.Parse(ownStatistics.body))
{
    var root = json.RootElement;
    Check(root.GetProperty("interactions").GetProperty("totalInteractionCount").GetInt64() == 5,
        "Statistics filter by authenticated account and All role");
    Check(root.GetProperty("uniqueUsers").GetProperty("uniqueCounterpartyCount").GetInt64() == 2,
        "Unique counterparty mapping");
    Check(root.GetProperty("dealsAndDeliveries").GetProperty("dealSuccessRatePercent").GetDecimal() == 50m,
        "Nullable SQL decimal mapping");
    Check(root.GetProperty("roles").GetProperty("mostPopularRoleCode").GetString() == "Deliverer",
        "Popular role mapping");
}
var newStatistics = await GetStatistics("1001");
using (var json = JsonDocument.Parse(newStatistics.body))
{
    Check(newStatistics.status == HttpStatusCode.OK, "New user statistics request");
    Check(json.RootElement.GetProperty("interactions").GetProperty("totalInteractionCount").GetInt64() == 0,
        "New user interaction count");
    Check(json.RootElement.GetProperty("dealsAndDeliveries").GetProperty("dealSuccessRatePercent").ValueKind == JsonValueKind.Null &&
        json.RootElement.GetProperty("roles").GetProperty("mostPopularRoleCode").ValueKind == JsonValueKind.Null,
        "Missing statistics values stay null");
}
var tiedStatistics = await GetStatistics("1004");
using (var json = JsonDocument.Parse(tiedStatistics.body))
    Check(json.RootElement.GetProperty("roles").GetProperty("isRolePopularityTied").GetBoolean() &&
        json.RootElement.GetProperty("roles").GetProperty("mostPopularRoleCode").ValueKind == JsonValueKind.Null,
        "Role tie is preserved");
var missingStatistics = await GetStatistics("1006");
Check(missingStatistics.status == HttpStatusCode.InternalServerError, "Missing aggregate is not reported as zero");

var statsCapture = new SearchSqlCapture();
var statsOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=127.0.0.1;Database=unused;User Id=unused;Password=unused;TrustServerCertificate=True", o => o.UseNetTopologySuite())
    .AddInterceptors(new SuppressSearchConnection(), statsCapture).Options;
await using (var sqlDb = new AppDbContext(statsOptions))
{
    var propagated = false;
    try { await new UserStatisticsService(sqlDb).GetAsync(9876543210L, CancellationToken.None); }
    catch (CapturedSearchSqlException) { propagated = true; }
    Check(propagated, "Database errors propagate without a successful statistics response");
    Check(statsCapture.Sql is not null && statsCapture.Sql.Contains("[dbo].[vUserActivityStatistics]") &&
        statsCapture.Sql.Contains("[userId]") && statsCapture.Sql.Contains("[roleCode]"), "Statistics use scoped view");
    Check(statsCapture.Parameters.Any(p => Equals(p.Value, 9876543210L)), "Statistics user ID is parameterized bigint");
}
Console.WriteLine("PASS: statistics authorization, isolation, mapping, NULL and SQL query");

await using (var db = new SearchTestDbContext(dbOptions))
{
    db.UserGeographicActivity.AddRange(
        new UserGeographicActivity { UserId = 1000, RoleCode = "All", Latitude = 50.45m, Longitude = -73.56m,
            ActivityPointCount = 8, DistinctDealCount = 5, ActivityRank = 1 },
        new UserGeographicActivity { UserId = 1000, RoleCode = "All", Latitude = -12.34m, Longitude = 15.67m,
            ActivityPointCount = 8, DistinctDealCount = 5, ActivityRank = 1 },
        new UserGeographicActivity { UserId = 1000, RoleCode = "All", Latitude = null, Longitude = null,
            ActivityPointCount = null, DistinctDealCount = null, ActivityRank = null },
        new UserGeographicActivity { UserId = 1000, RoleCode = "Deliverer", Latitude = 1, Longitude = 1, ActivityRank = 1 },
        new UserGeographicActivity { UserId = 1001, RoleCode = "All", Latitude = 2, Longitude = 2,
            ActivityPointCount = 1, DistinctDealCount = 1, ActivityRank = 1 });
    await db.SaveChangesAsync();
}

async Task<(HttpStatusCode status, string body)> GetGeography(string? subject, string query = "")
{
    using var request = new HttpRequestMessage(HttpMethod.Get, "/api/statistics/me/geography" + query);
    if (subject is not null)
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(subject));
    using var response = await client.SendAsync(request);
    return (response.StatusCode, await response.Content.ReadAsStringAsync());
}

Check((await GetGeography(null)).status == HttpStatusCode.Unauthorized, "Geography requires authentication");
var geography = await GetGeography("1000", "?userId=1001");
Check(geography.status == HttpStatusCode.OK, "Geography request succeeded");
using (var json = JsonDocument.Parse(geography.body))
{
    var items = json.RootElement.GetProperty("items").EnumerateArray().ToArray();
    Check(items.Length == 3, "Geography returns all All rows for authenticated account only");
    Check(items.Count(x => x.GetProperty("activityRank").ValueKind == JsonValueKind.Number &&
        x.GetProperty("activityRank").GetInt64() == 1) == 2, "All tied top ranks are retained");
    var point = items.Single(x => x.GetProperty("latitude").ValueKind == JsonValueKind.Number &&
        x.GetProperty("latitude").GetDecimal() == 50.45m);
    Check(point.GetProperty("longitude").GetDecimal() == -73.56m &&
        point.GetProperty("activityPointCount").GetInt64() == 8 &&
        point.GetProperty("distinctDealCount").GetInt64() == 5, "Geography coordinates and counts map precisely");
    var nullPoint = items.Single(x => x.GetProperty("latitude").ValueKind == JsonValueKind.Null);
    Check(nullPoint.GetProperty("longitude").ValueKind == JsonValueKind.Null &&
        nullPoint.GetProperty("activityPointCount").ValueKind == JsonValueKind.Null &&
        nullPoint.GetProperty("distinctDealCount").ValueKind == JsonValueKind.Null &&
        nullPoint.GetProperty("activityRank").ValueKind == JsonValueKind.Null, "Geography SQL NULL values are preserved");
}
var oneGeography = await GetGeography("1001");
using (var json = JsonDocument.Parse(oneGeography.body))
    Check(oneGeography.status == HttpStatusCode.OK && json.RootElement.GetProperty("items").GetArrayLength() == 1,
        "Single geography record");
var emptyGeography = await GetGeography("1004");
using (var json = JsonDocument.Parse(emptyGeography.body))
    Check(emptyGeography.status == HttpStatusCode.OK && json.RootElement.GetProperty("items").GetArrayLength() == 0,
        "Empty geography collection");

var geoCapture = new SearchSqlCapture();
var geoOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=unused.invalid;Database=SearchTests;Integrated Security=true", o => o.UseNetTopologySuite())
    .AddInterceptors(new SuppressSearchConnection(), geoCapture).Options;
await using (var sqlDb = new AppDbContext(geoOptions))
{
    var propagated = false;
    try { await new UserStatisticsService(sqlDb).GetGeographyAsync(9876543210L, CancellationToken.None); }
    catch (CapturedSearchSqlException) { propagated = true; }
    Check(propagated, "Geography database errors propagate");
    Check(geoCapture.Sql is not null && geoCapture.Sql.Contains("[dbo].[vUserGeographicActivity]") &&
        geoCapture.Sql.Contains("[userId]") && geoCapture.Sql.Contains("[roleCode]") &&
        !geoCapture.Sql.Contains("OFFSET") && !geoCapture.Sql.Contains("TOP("), "Geography reads all scoped view rows");
    Check(geoCapture.Parameters.Any(p => Equals(p.Value, 9876543210L)), "Geography user ID is parameterized bigint");
}
Console.WriteLine("PASS: geography authorization, isolation, mapping, NULL, ranking and SQL query");

// Capture the SQL without connecting to a database. The filter must precede pagination.
foreach (var onlyAvailable in new[] { false, true })
{
    var activityCapture = new SearchSqlCapture();
    var activityOptions = new DbContextOptionsBuilder<AppDbContext>()
        .UseSqlServer("Server=unused.invalid;Database=SearchTests;Integrated Security=true",
            sql => sql.UseNetTopologySuite())
        .AddInterceptors(new SuppressSearchConnection(), activityCapture).Options;
    await using var activityDb = new AppDbContext(activityOptions);
    var controller = new ActivityController(activityDb)
    {
        ControllerContext = new Microsoft.AspNetCore.Mvc.ControllerContext
        {
            HttpContext = new Microsoft.AspNetCore.Http.DefaultHttpContext
            {
                User = new ClaimsPrincipal(new ClaimsIdentity(new[] { new Claim("sub", "1000") }))
            }
        }
    };
    try { await controller.RequesterOrders(null, 2, 7, onlyAvailable); }
    catch (CapturedSearchSqlException) { }
    var sqlText = activityCapture.Sql ?? "";
    Check(sqlText.Contains("authorDeliveryRequesterUserId") &&
          sqlText.IndexOf("isAvailableAsInitiator", StringComparison.OrdinalIgnoreCase) >= 0 &&
          sqlText.IndexOf("isAvailableAsInitiator", StringComparison.OrdinalIgnoreCase) < sqlText.IndexOf("OFFSET", StringComparison.OrdinalIgnoreCase),
        "Requester initiator availability is applied before pagination");
    Check(activityCapture.Parameters.Any(p => Equals(p.Value, onlyAvailable)), "Availability option is parameterized");
    Check(activityCapture.Parameters.Any(p => Equals(p.Value, 1000L)), "Requester list is scoped to the JWT user");
}
Console.WriteLine("PASS: requester initiator filter SQL");

var routingConfig = new Microsoft.Extensions.Configuration.ConfigurationBuilder()
    .AddInMemoryCollection(new Dictionary<string, string?> { ["Routing:BaseUrl"] = "https://routing.test/", ["Routing:BearerToken"] = "test-token" }).Build();
var routeHandler = new RoutingTestHandler();
var routeClient = new OsrmRoutingService(new HttpClient(routeHandler), routingConfig);
var routePoints = new[] { new RoutePoint(50.45, 30.52), new RoutePoint(50.46, 30.54) };
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":123.5}],\"waypoints\":[{\"distance\":0},{\"distance\":1000}]}";
Check(await routeClient.DurationAsync(routePoints, CancellationToken.None) == 123.5, "OSRM duration in seconds");
Check(routeHandler.LastUri!.Contains("30.52,50.45;30.54,50.46"), "OSRM longitude and latitude order");
Check(routeHandler.Authorization == "Bearer test-token", "OSRM proxy receives configured bearer credential");
Check(routeHandler.LastUri!.Contains("radiuses=1000;1000"), "OSRM receives the snap limit for both waypoints");
var deliveryPoints = new[] { routePoints[0], new RoutePoint(50.451, 30.521), new RoutePoint(50.455, 30.531), routePoints[1] };
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":123.5}],\"waypoints\":[{\"distance\":1},{\"distance\":2},{\"distance\":3},{\"distance\":4}]}";
await routeClient.DurationAsync(deliveryPoints, CancellationToken.None);
Check(routeHandler.LastUri!.Contains("30.52,50.45;30.521,50.451;30.531,50.455;30.54,50.46"), "OSRM preserves pickup and delivery order");
Check(routeHandler.LastUri!.Contains("radiuses=1000;1000;1000;1000"), "OSRM receives the limit for all four waypoints");
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":1}],\"waypoints\":[{\"distance\":1},{\"distance\":2},{\"distance\":3},{\"distance\":1000.01}]}";
try { await routeClient.DurationAsync(deliveryPoints, CancellationToken.None); Check(false, "Fourth waypoint outside limit must fail"); }
catch (RoutingException ex) { Check(ex.Code == "routing_snap_too_far", "Every waypoint is checked"); }
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":123.5}],\"waypoints\":[{\"distance\":0},{\"distance\":1000.01}]}";
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Too distant snap must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 422 && ex.Code == "routing_snap_too_far", "Excessive snap rejected"); }
foreach (var bad in new[] { "[]", "[{\"distance\":0}]", "[{\"distance\":0},{\"distance\":-1}]", "[{\"distance\":0},{}]", "[{\"distance\":0},{\"distance\":\"1\"}]" })
{
    routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":1}],\"waypoints\":" + bad + "}";
    try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Invalid waypoint must fail"); }
    catch (RoutingException ex) { Check(ex.StatusCode == 502, "Invalid waypoints rejected"); }
}
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":1}]}";
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Missing waypoints must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 502, "Missing waypoints rejected"); }
var customConfig = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Routing:BaseUrl"] = "https://routing.test", ["Routing:MaxSnapDistanceMeters"] = "500" }).Build();
var customClient = new OsrmRoutingService(new HttpClient(routeHandler), customConfig);
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":1}],\"waypoints\":[{\"distance\":500},{\"distance\":0}]}";
Check(await customClient.DurationAsync(routePoints, CancellationToken.None) == 1 && routeHandler.LastUri!.Contains("radiuses=500;500"), "Configured boundary accepted");
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":1}],\"waypoints\":[{\"distance\":500.01},{\"distance\":0}]}";
try { await customClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Custom limit exceeded"); }
catch (RoutingException ex) { Check(ex.Code == "routing_snap_too_far", "Custom limit enforced"); }
foreach (var bad in new[] { "", "0", "-1", "NaN", "Infinity", "1e309", "abc" })
{
    var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?> { ["Routing:BaseUrl"] = "https://routing.test", ["Routing:MaxSnapDistanceMeters"] = bad }).Build();
    try { await new OsrmRoutingService(new HttpClient(routeHandler), config).DurationAsync(routePoints, CancellationToken.None); Check(false, "Invalid radius must fail"); }
    catch (RoutingException ex) { Check(ex.StatusCode == 503 && ex.Code == "routing_not_configured", "Invalid radius configuration rejected"); }
}
var unconfiguredClient = new OsrmRoutingService(new HttpClient(routeHandler), new ConfigurationBuilder().Build());
try { await unconfiguredClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Missing routing URL must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 503 && ex.Code == "routing_not_configured", "Missing URL is not a fake successful route"); }
routeHandler.Status = HttpStatusCode.BadRequest;
routeHandler.Body = "{\"code\":\"NoRoute\"}";
Check(await routeClient.DurationAsync(routePoints, CancellationToken.None) is null, "OSRM NoRoute");
routeHandler.Body = "{\"code\":\"NoSegment\"}";
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "NoSegment must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 422 && ex.Code == "routing_no_segment", "NoSegment maps to 422"); }
routeHandler.Status = HttpStatusCode.OK;
routeHandler.Body = "{\"code\":\"Ok\",\"routes\":[{\"duration\":\"bad\"}]}";
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Invalid duration must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 502, "Invalid duration maps to 502"); }
routeHandler.Failure = new HttpRequestException();
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Network failure must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 503, "Network failure maps to 503"); }
routeHandler.Failure = new TaskCanceledException();
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Timeout must fail"); }
catch (RoutingException ex) { Check(ex.StatusCode == 504, "Timeout maps to 504"); }
routeHandler.Failure = null;
using (var cancelled = new CancellationTokenSource())
{
    cancelled.Cancel();
    try { await routeClient.DurationAsync(routePoints, cancelled.Token); Check(false, "Cancellation must propagate"); }
    catch (OperationCanceledException) { Check(true, "Caller cancellation propagates"); }
}
routeHandler.Status = HttpStatusCode.TooManyRequests;
routeHandler.Body = "{\"code\":\"NoRoute\"}";
try { await routeClient.DurationAsync(routePoints, CancellationToken.None); Check(false, "Provider error cannot mean no route"); }
catch (RoutingException ex) { Check(ex.StatusCode == 503, "Provider 429 does not produce an empty successful result"); }
Console.WriteLine("PASS: OSRM HTTP mapping and errors with test handler");
var scored = new[]
{
    new CompatibleOrder(new SearchPair { DeliveryRequesterIntentId = 1 }, new SearchCompatibility(600, 800, 200)),
    new CompatibleOrder(new SearchPair { DeliveryRequesterIntentId = 2 }, new SearchCompatibility(600, 700, 100)),
    new CompatibleOrder(new SearchPair { DeliveryRequesterIntentId = 3 }, new SearchCompatibility(600, 650, 50))
};
var routingPlan = new PlannedRouteService();
var routed = await CompatibleOrderSearchService.CalculateAsync(new[]
{
    new SearchPair { DeliveryRequesterIntentId = 1, ReceivingLatitude = 1 },
    new SearchPair { DeliveryRequesterIntentId = 2, ReceivingLatitude = 2 },
    new SearchPair { DeliveryRequesterIntentId = 3, ReceivingLatitude = 3 }
}, "Deliverer", routingPlan, CancellationToken.None);
var routedPage = CompatibleOrderSearchService.Paginate(routed, "Deliverer", 1, 1);
Check(routedPage.Items[0].Order.DeliveryRequesterIntentId == 3 && routedPage.HasMore,
    "NoRoute is excluded and fastest candidate outside first SQL page wins");
Check(routingPlan.BaseCalls == 1 && routingPlan.DeliveryCalls == 3, "Deliverer baseline is shared within request");
try
{
    await CompatibleOrderSearchService.CalculateAsync(new[] { new SearchPair() }, "Deliverer", new FailingRouteService(false), CancellationToken.None);
    Check(false, "Missing original route must fail");
}
catch (RoutingException ex) { Check(ex.Code == "original_route_unavailable", "Missing original route is not an empty result"); }
try
{
    await CompatibleOrderSearchService.CalculateAsync(new[] { new SearchPair() }, "Deliverer", new FailingRouteService(true), CancellationToken.None);
    Check(false, "Router failure must fail the full calculation");
}
catch (RoutingException ex) { Check(ex.StatusCode == 503, "Router failure is propagated"); }
try
{
    await CompatibleOrderSearchService.CalculateAsync(new[] { new SearchPair() }, "Deliverer", new NegativeRouteService(), CancellationToken.None);
    Check(false, "Negative route difference must fail");
}
catch (RoutingException ex) { Check(ex.Code == "negative_detour", "Negative difference is not silently clamped"); }
var firstPage = CompatibleOrderSearchService.Paginate(scored, "Deliverer", 1, 2);
var secondPage = CompatibleOrderSearchService.Paginate(scored, "Deliverer", 2, 2);
Check(firstPage.Items.Select(x => x.Order.DeliveryRequesterIntentId).SequenceEqual(new long[] { 3, 2 }) && firstPage.HasMore,
    "Global route sort precedes first page");
Check(secondPage.Items.Select(x => x.Order.DeliveryRequesterIntentId).SequenceEqual(new long[] { 1 }) && !secondPage.HasMore,
    "Global route sort and final page");
foreach (var (subject, path, status) in new[]
{
    ((string?)null, "/api/requester/orders/search?initiatorOrderId=180", HttpStatusCode.Unauthorized),
    ("1000", "/api/requester/orders/search?initiatorOrderId=180", HttpStatusCode.Forbidden),
    ("1001", "/api/requester/orders/search?initiatorOrderId=0", HttpStatusCode.BadRequest),
    ("1001", "/api/requester/orders/search?initiatorOrderId=180&sortBy=unknown", HttpStatusCode.BadRequest),
    ("1001", "/api/requester/orders/search?initiatorOrderId=180&sortBy=", HttpStatusCode.BadRequest),
    ("1001", "/api/requester/orders/search/264?initiatorOrderId=0", HttpStatusCode.BadRequest),
    ("1001", "/api/deliverer/orders/search/180?initiatorOrderId=264", HttpStatusCode.Forbidden)
})
{
    using var accessRequest = new HttpRequestMessage(HttpMethod.Get, path);
    if (subject is not null) accessRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(subject));
    using var response = await client.SendAsync(accessRequest);
    Check(response.StatusCode == status, $"{path} role and input check");
}
Console.WriteLine("PASS: route pagination, authorization and validation");
if (Environment.GetEnvironmentVariable("PASSBY_SEARCH_LIVE_CHECK") == "1")
{
    var liveConfig = new ConfigurationBuilder().AddUserSecrets(typeof(AppDbContext).Assembly).Build();
    var liveConnection = liveConfig.GetConnectionString("DefaultConnection") ?? throw new InvalidOperationException("Missing database configuration");
    var connectionInfo = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(liveConnection);
    if (connectionInfo.UserID != "passby_backend" || connectionInfo.IntegratedSecurity)
        throw new InvalidOperationException("Live test requires passby_backend");
    var liveOptions = new DbContextOptionsBuilder<AppDbContext>().UseSqlServer(liveConnection, sql => sql.UseNetTopologySuite()).Options;
    await using var liveDb = new AppDbContext(liveOptions);
    var liveService = new CompatibleOrderSearchService(liveDb, new FakeRouteService());
    var fromDeliverer = await liveService.SearchAsync(19, "Deliverer", new OrderContextSearchRequest { InitiatorOrderId = 180 }, 1, 20, null, CancellationToken.None);
    Check(fromDeliverer.Items.Any(x => x.Order.DeliveryRequesterIntentId == 264), "Live requester candidate 264");
    var fromRequester = await liveService.SearchAsync(74, "DeliveryRequester", new OrderContextSearchRequest { InitiatorOrderId = 264 }, 1, 20, 180, CancellationToken.None);
    Check(fromRequester.Items.Count == 1 && fromRequester.Items[0].Order.DelivererIntentId == 180, "Live deliverer detail 180");
    try
    {
        await liveService.SearchAsync(19, "Deliverer", new OrderContextSearchRequest { InitiatorOrderId = 179 }, 1, 20, null, CancellationToken.None);
        Check(false, "A foreign order cannot be used as initiator");
    }
    catch (Microsoft.Data.SqlClient.SqlException ex) { Check(ex.Number == 53508, "Foreign initiator rejected by live procedure"); }
    var liveBuilder = WebApplication.CreateBuilder(new WebApplicationOptions
    {
        EnvironmentName = "Testing", ApplicationName = typeof(DelivererOrderSearchController).Assembly.FullName
    });
    liveBuilder.Logging.ClearProviders();
    liveBuilder.WebHost.UseUrls("http://127.0.0.1:0");
    liveBuilder.Services.AddControllers().AddApplicationPart(typeof(DelivererOrderSearchController).Assembly);
    liveBuilder.Services.AddDbContext<AppDbContext>(o => o.UseSqlServer(liveConnection, sql => sql.UseNetTopologySuite()));
    liveBuilder.Services.AddScoped<DelivererOrderService>();
    liveBuilder.Services.AddScoped<CompatibleOrderSearchService>();
    liveBuilder.Services.AddSingleton<IRoutingService, FakeRouteService>();
    liveBuilder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
    {
        o.MapInboundClaims = false;
        o.EventsType = typeof(AccountJwtBearerEvents);
        o.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true, ValidIssuer = "search-tests", ValidateAudience = true, ValidAudience = "search-tests",
            ValidateIssuerSigningKey = true, IssuerSigningKey = key, ValidateLifetime = true, ClockSkew = TimeSpan.Zero
        };
    });
    liveBuilder.Services.AddRoleAuthorization();
    liveBuilder.Services.AddSingleton<IRoleStore, SearchTestRoleStore>();
    await using var liveApp = liveBuilder.Build();
    liveApp.UseAuthentication();
    liveApp.UseAuthorization();
    liveApp.MapControllers();
    await liveApp.StartAsync();
    using var liveHttp = new HttpClient { BaseAddress = new Uri(liveApp.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single()) };
    using var liveRequest = new HttpRequestMessage(HttpMethod.Get, "/api/requester/orders/search?initiatorOrderId=180&pageSize=20");
    liveRequest.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("19"));
    using var liveResponse = await liveHttp.SendAsync(liveRequest);
    Check(liveResponse.StatusCode == HttpStatusCode.OK, "HTTP requester search with live SQL and fake router");
    using var liveJson = JsonDocument.Parse(await liveResponse.Content.ReadAsStringAsync());
    Check(liveJson.RootElement.GetProperty("items").EnumerateArray().Any(item => item.GetProperty("order").GetProperty("deliveryRequesterIntentId").GetInt64() == 264),
        "HTTP requester search returns live candidate");
    await liveApp.StopAsync();
    Console.WriteLine("PASS: live database search in both directions with fake routing");
}
await app.StopAsync();
Console.WriteLine($"PASS: {checks} assertions");

sealed class SearchTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        // Only the test provider needs a key to seed the otherwise keyless CURRENT view.
        modelBuilder.Entity<DelivererIntentDetails>().HasKey(x => x.DelivererIntentId);
        modelBuilder.Entity<UserActivityStatistics>().HasKey(x => new { x.UserId, x.RoleCode });
        modelBuilder.Entity<UserGeographicActivity>().Property<int>("TestId").ValueGeneratedOnAdd();
        modelBuilder.Entity<UserGeographicActivity>().HasKey("TestId");
    }
}

sealed class RoutingTestHandler : HttpMessageHandler
{
    public string Body { get; set; } = "";
    public HttpStatusCode Status { get; set; } = HttpStatusCode.OK;
    public Exception? Failure { get; set; }
    public string? LastUri { get; private set; }
    public string? Authorization { get; private set; }
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        LastUri = request.RequestUri!.AbsoluteUri;
        Authorization = request.Headers.Authorization?.ToString();
        if (Failure is not null) throw Failure;
        return Task.FromResult(new HttpResponseMessage(Status) { Content = new StringContent(Body) });
    }
}

sealed class FakeRouteService : IRoutingService
{
    public Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken)
        => Task.FromResult<double?>(points.Count == 2 ? 600 : 750);
}

sealed class PlannedRouteService : IRoutingService
{
    private int _baseCalls;
    private int _deliveryCalls;
    public int BaseCalls => _baseCalls;
    public int DeliveryCalls => _deliveryCalls;
    public Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken)
    {
        if (points.Count == 2) { Interlocked.Increment(ref _baseCalls); return Task.FromResult<double?>(100); }
        Interlocked.Increment(ref _deliveryCalls);
        return Task.FromResult<double?>(points[1].Latitude switch { 1 => 300, 2 => null, _ => 150 });
    }
}

sealed class FailingRouteService(bool fail) : IRoutingService
{
    public Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken)
    {
        if (fail) throw new RoutingException(503, "routing_unavailable");
        return Task.FromResult<double?>(null);
    }
}

sealed class NegativeRouteService : IRoutingService
{
    public Task<double?> DurationAsync(IReadOnlyList<RoutePoint> points, CancellationToken cancellationToken)
        => Task.FromResult<double?>(points.Count == 2 ? 200 : 100);
}

sealed class SearchTestRoleStore : IRoleStore
{
    public Task<AccountRoles?> GetAccountRolesAsync(long userId, CancellationToken ct = default)
    {
        AccountRoles? result = userId == 1005 ? null : new AccountRoles(userId, userId == 1002,
            userId is 1001 or 19
                ? new[] { new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, false) }
                : userId == 1004
                    ? new[]
                    {
                        new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, false),
                        new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, false)
                    }
                    : new[] { new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, userId == 1003) });
        return Task.FromResult(result);
    }

    public Task<bool> AddRoleAsync(long userId, string roleName, CancellationToken ct = default)
        => throw new NotSupportedException();
}

sealed class CapturedSearchSqlException : Exception;

sealed class SuppressSearchConnection : DbConnectionInterceptor
{
    public override ValueTask<InterceptionResult> ConnectionOpeningAsync(DbConnection connection,
        ConnectionEventData eventData, InterceptionResult result, CancellationToken ct = default)
        => ValueTask.FromResult(InterceptionResult.Suppress());
}

sealed class SearchSqlCapture : DbCommandInterceptor
{
    public string? Sql { get; private set; }
    public List<(object Value, byte Precision, byte Scale)> Parameters { get; } = new();

    public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(
        DbCommand command, CommandEventData eventData, InterceptionResult<DbDataReader> result,
        CancellationToken ct = default)
    {
        Sql = command.CommandText;
        Parameters.Clear();
        Parameters.AddRange(command.Parameters.Cast<DbParameter>()
            .Select(p => (p.Value!, p.Precision, p.Scale)));
        throw new CapturedSearchSqlException();
    }
}
