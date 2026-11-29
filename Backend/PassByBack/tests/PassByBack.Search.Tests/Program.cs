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
using Microsoft.Extensions.Logging;
using Microsoft.IdentityModel.Tokens;
using NetTopologySuite.Geometries;
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.Data;
using PassByBack.Models.DelivererOrders;
using PassByBack.Models.Views;
using PassByBack.Services;

// Executable regression suite: exits nonzero on any failure. Never connects to a database.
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
builder.Services.AddSwaggerGen();
builder.Services.AddScoped<AppDbContext>(_ => new SearchTestDbContext(dbOptions));
builder.Services.AddScoped<DelivererOrderService>();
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
        "availableMaxDepth", "availableMaxHeight", "availableMaxLength", "availableMaxWeight",
        "delivererIntentId", "departureTimeAtUtc", "endLatitude", "endLongitude",
        "maxRewardReceived", "minRewardReceived", "startLatitude", "startLongitude"
    }), "Response item changed");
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
    Check(operation.Parameters.Count == 11, "Swagger search parameter count");
    foreach (var name in new[] { "page", "pageSize", "departureFrom", "departureTo",
        "weight", "length", "depth", "height", "minReward", "maxReward", "sortBy" })
        Check(operation.Parameters.Any(p => string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase) &&
            !p.Required && p.In == Microsoft.OpenApi.Models.ParameterLocation.Query),
            "Swagger optional query parameter: " + name);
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
await app.StopAsync();
Console.WriteLine($"PASS: {checks} assertions");

sealed class SearchTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        // Only the test provider needs a key to seed the otherwise keyless CURRENT view.
        modelBuilder.Entity<DelivererIntentDetails>().HasKey(x => x.DelivererIntentId);
    }
}

sealed class SearchTestRoleStore : IRoleStore
{
    public Task<AccountRoles?> GetAccountRolesAsync(long userId, CancellationToken ct = default)
    {
        AccountRoles? result = userId == 1005 ? null : new AccountRoles(userId, userId == 1002,
            userId == 1001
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
