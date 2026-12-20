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
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.Data;
using PassByBack.Models.Views;
using PassByBack.Services;
using Swashbuckle.AspNetCore.Swagger;

// Standalone regression suite. Default execution uses only in-memory views and captures SQL without connecting.
if (args.Contains("--live"))
{
    await CheckLiveAsync();
    return;
}

var checks = 0;
void Check(bool valid, string description)
{
    if (!valid) throw new Exception(description);
    checks++;
}

const long target = 5000000001L;
var now = new DateTime(2026, 12, 15, 20, 0, 0, DateTimeKind.Utc).AddTicks(1234567);
var options = new DbContextOptionsBuilder<AppDbContext>().UseInMemoryDatabase(Guid.NewGuid().ToString()).Options;
await using (var seed = new ProfileTestDbContext(options))
{
    UserPublicProfile Profile(long id, string role, bool? isAvailable = true, bool? verified = true,
        decimal? rating = null, long reviews = 0) => new()
    {
        UserId = id, RoleCode = role, GivenName = "Example", FamilyName = "User", RegisteredAtUtc = now,
        IsVerified = verified, IsAvailable = isAvailable, AverageRating = rating, ReviewCount = reviews,
        HasRating = reviews > 0
    };
    seed.UserPublicProfiles.AddRange(
        Profile(target, AppRoles.Deliverer, rating: 4.50m, reviews: 6),
        Profile(target, AppRoles.DeliveryRequester, rating: 3.25m, reviews: 2),
        Profile(target + 1, AppRoles.Deliverer), // new account, zero statistics
        Profile(target + 2, AppRoles.DeliveryRequester), // missing statistics row
        Profile(target + 3, AppRoles.Deliverer, isAvailable: false), // blocked account or role
        Profile(target + 4, AppRoles.Deliverer, isAvailable: false, verified: false), // expired/unverified
        Profile(target + 5, AppRoles.Deliverer, isAvailable: null), // unknown availability
        Profile(target + 6, AppRoles.Deliverer, isAvailable: true), // available role of dual-role account
        Profile(target + 6, AppRoles.DeliveryRequester, isAvailable: false));
    seed.UserActivityStatistics.AddRange(
        new UserActivityStatistics { UserId = target, RoleCode = AppRoles.Deliverer,
            FulfilledDealCount = 8, FailedDealCount = 2, DealSuccessRatePercent = 80m, DraftDealCount = 999,
            UniqueCounterpartyCount = 456 },
        new UserActivityStatistics { UserId = target, RoleCode = AppRoles.DeliveryRequester,
            FulfilledDealCount = 1, FailedDealCount = 3, DealSuccessRatePercent = 25m },
        new UserActivityStatistics { UserId = target, RoleCode = "All", FulfilledDealCount = 9, FailedDealCount = 5 },
        new UserActivityStatistics { UserId = target + 1, RoleCode = AppRoles.Deliverer });
    await seed.SaveChangesAsync();
}

var key = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32));
var builder = WebApplication.CreateBuilder(new WebApplicationOptions
{
    EnvironmentName = "Testing",
    ApplicationName = typeof(UserPublicProfileController).Assembly.FullName
});
builder.Logging.ClearProviders();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Services.AddControllers(o => o.Filters.Add<TrustedRequestValidationProbe>()).AddApplicationPart(typeof(UserPublicProfileController).Assembly);
builder.Services.AddSwaggerGen(o =>
{
    o.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme { Type = SecuritySchemeType.Http, Scheme = "bearer" });
    o.OperationFilter<PublicProfileOperationFilter>();
    o.OperationFilter<TrustedConnectionOperationFilter>();
});
builder.Services.AddScoped<AppDbContext>(_ => new ProfileTestDbContext(options));
builder.Services.AddScoped<UserPublicProfileService>();
builder.Services.AddScoped<TrustedConnectionsService>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
{
    o.MapInboundClaims = false;
    o.EventsType = typeof(AccountJwtBearerEvents);
    o.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true, ValidIssuer = "profile-tests", ValidateAudience = true, ValidAudience = "profile-tests",
        ValidateIssuerSigningKey = true, IssuerSigningKey = key, ValidateLifetime = true
    };
});
builder.Services.AddRoleAuthorization();
builder.Services.AddRateLimiter(PhoneSearchRateLimit.Configure);
builder.Services.AddSingleton<IRoleStore, ProfileTestRoleStore>();
await using var app = builder.Build();
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();
app.MapControllers();
await app.StartAsync();
using var client = new HttpClient
{
    BaseAddress = new Uri(app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single())
};

string Token(string subject, bool expired = false) => new JwtSecurityTokenHandler().WriteToken(new JwtSecurityToken(
    "profile-tests", "profile-tests", [new Claim("sub", subject)],
    expires: DateTime.UtcNow.AddMinutes(expired ? -10 : 10),
    signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256)));

foreach (var (body, expected) in new[]
{
    ("{\"receiverUserId\":48}", HttpStatusCode.NoContent),
    ("{\"receiverUserId\":0}", HttpStatusCode.BadRequest),
    ("{\"receiverUserId\":-1}", HttpStatusCode.BadRequest),
    ("{}", HttpStatusCode.BadRequest)
})
{
    using var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/requests");
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1001"));
    request.Content = new StringContent(body, System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == expected, $"Trusted request validation: expected {expected}, got {response.StatusCode}: {await response.Content.ReadAsStringAsync()}");
}

// The probe intercepts successful validation before the action can access any database.
foreach (var (body, expected) in new[]
{
    ("{\"phoneNumber\":\"+380991234567\"}", HttpStatusCode.NoContent),
    ("{\"phoneNumber\":\"380991234567\"}", HttpStatusCode.BadRequest),
    ("{\"phoneNumber\":\"+012345\"}", HttpStatusCode.BadRequest),
    ("{\"phoneNumber\":\"+123\\n\"}", HttpStatusCode.BadRequest),
    ("{}", HttpStatusCode.BadRequest)
})
{
    using var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/search");
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1001"));
    request.Content = new StringContent(body, System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == expected, $"Phone validation: expected {expected}, got {response.StatusCode}");
}
for (var index = 0; index < 6; index++)
{
    using var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/search");
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1001"));
    request.Content = new StringContent("{\"phoneNumber\":\"+380991234567\"}", System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == (index < 5 ? HttpStatusCode.NoContent : HttpStatusCode.TooManyRequests), "Phone search limit is 10 requests per authenticated user");
}
using (var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/search"))
{
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1002"));
    request.Content = new StringContent("{\"phoneNumber\":\"+380991234567\"}", System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == HttpStatusCode.NoContent, "A different user has an independent rate limit");
}
using (var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/search"))
{
    request.Content = new StringContent("{\"phoneNumber\":\"+380991234567\"}", System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == HttpStatusCode.Unauthorized, "Phone search requires authentication");
}
using (var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/search"))
{
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1004"));
    request.Content = new StringContent("{\"phoneNumber\":\"+380991234567\"}", System.Text.Encoding.UTF8, "application/json");
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == HttpStatusCode.Forbidden, "Phone search requires an active role");
}
using (var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/1/terminate"))
{
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == HttpStatusCode.Unauthorized, "Termination requires authentication");
}
using (var request = new HttpRequestMessage(HttpMethod.Post, "/api/trusted-connections/0/terminate"))
{
    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token("1001"));
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == HttpStatusCode.NotFound, "Termination route requires a positive ID");
}

async Task<JsonDocument> Get(long id, string? role = AppRoles.Deliverer, string? viewer = "1001",
    HttpStatusCode expected = HttpStatusCode.OK, bool expired = false)
{
    using var request = new HttpRequestMessage(HttpMethod.Get,
        $"/api/users/{id}/public-profile" + (role is null ? "" : "?role=" + Uri.EscapeDataString(role)));
    if (viewer is not null) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(viewer, expired));
    using var response = await client.SendAsync(request);
    var body = await response.Content.ReadAsStringAsync();
    Check(response.StatusCode == expected, $"HTTP expected {expected}; got {response.StatusCode}: {body}");
    if (expected == HttpStatusCode.OK)
        Check(response.Headers.CacheControl?.NoStore == true, "Public profile is not cached after verification or blocking changes");
    return JsonDocument.Parse(string.IsNullOrEmpty(body) ? "{}" : body);
}

using (var json = await Get(target))
{
    var row = json.RootElement;
    Check(row.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[]
    {
        "familyName", "givenName", "isVerified", "rating", "registeredAtUtc", "roleCode", "statistics", "userId"
    }), "Only the explicit public profile fields are serialized");
    Check(row.GetProperty("userId").GetInt64() == target && row.GetProperty("roleCode").GetString() == AppRoles.Deliverer,
        "BIGINT user ID and selected role");
    Check(row.GetProperty("givenName").GetString() == "Example" && row.GetProperty("familyName").GetString() == "User" &&
        row.GetProperty("isVerified").GetBoolean(), "Public verified names and fact");
    Check(row.GetProperty("registeredAtUtc").GetDateTime() == now &&
        row.GetProperty("registeredAtUtc").GetString()!.EndsWith('Z'), "UTC registration with tick precision");
    var rating = row.GetProperty("rating");
    Check(rating.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[] { "averageRating", "hasRating", "reviewCount" }),
        "Only public rating aggregate");
    Check(rating.GetProperty("averageRating").GetDecimal() == 4.50m && rating.GetProperty("reviewCount").GetInt64() == 6 &&
        rating.GetProperty("hasRating").GetBoolean(), "Deliverer rating");
    var stats = row.GetProperty("statistics");
    Check(stats.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[]
        { "dealSuccessRatePercent", "failedDealCount", "fulfilledDealCount" }), "Reputation metrics whitelist");
    Check(stats.GetProperty("fulfilledDealCount").GetInt64() == 8 && stats.GetProperty("failedDealCount").GetInt64() == 2 &&
        stats.GetProperty("dealSuccessRatePercent").GetDecimal() == 80m, "Deliverer statistics, not All");
}
using (var json = await Get(target, "deliveryrequester", viewer: "1002"))
{
    Check(json.RootElement.GetProperty("roleCode").GetString() == AppRoles.DeliveryRequester, "Both caller roles allowed and role normalized");
    Check(json.RootElement.GetProperty("rating").GetProperty("averageRating").GetDecimal() == 3.25m &&
        json.RootElement.GetProperty("statistics").GetProperty("dealSuccessRatePercent").GetDecimal() == 25m,
        "Dual-role profile uses requester data only");
}
using (var json = await Get(target + 1))
{
    var rating = json.RootElement.GetProperty("rating");
    Check(rating.GetProperty("averageRating").ValueKind == JsonValueKind.Null && !rating.GetProperty("hasRating").GetBoolean() &&
        rating.GetProperty("reviewCount").GetInt64() == 0, "No rating is not zero stars");
    var stats = json.RootElement.GetProperty("statistics");
    Check(stats.GetProperty("fulfilledDealCount").GetInt64() == 0 && stats.GetProperty("failedDealCount").GetInt64() == 0 &&
        stats.GetProperty("dealSuccessRatePercent").ValueKind == JsonValueKind.Null, "Empty activity is zero counts and null percentage");
}
using (var json = await Get(target + 2, AppRoles.DeliveryRequester))
    Check(json.RootElement.GetProperty("statistics").ValueKind == JsonValueKind.Null, "Missing aggregate row does not invent activity");
foreach (var id in new[] { target + 3, target + 4, target + 5, target + 100 })
    using (await Get(id, expected: HttpStatusCode.NotFound)) { }
using (await Get(target + 1, AppRoles.DeliveryRequester, expected: HttpStatusCode.NotFound)) { }
using (await Get(target + 6, AppRoles.DeliveryRequester, expected: HttpStatusCode.NotFound)) { }
using (await Get(target + 6)) { }
foreach (var role in new[] { null, "", "All", "administrator", "Deliverer,DeliveryRequester" })
    using (await Get(target, role, expected: HttpStatusCode.BadRequest)) { }
foreach (var viewer in new[] { null, "1003", "1005", "bad-subject", "0" })
    using (await Get(target, viewer: viewer, expected: HttpStatusCode.Unauthorized)) { }
using (await Get(target, expired: true, expected: HttpStatusCode.Unauthorized)) { }
foreach (var viewer in new[] { "1004", "1006" })
    using (await Get(target, viewer: viewer, expected: HttpStatusCode.Forbidden)) { }

var swagger = app.Services.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
var phoneOperation = swagger.Paths["/api/trusted-connections/search"].Operations[OperationType.Post];
var terminationOperation = swagger.Paths["/api/trusted-connections/{connectionId}/terminate"].Operations[OperationType.Post];
Check(phoneOperation.Description.Contains("10 requests") && phoneOperation.Responses.ContainsKey("429"), "Swagger documents phone search throttling");
Check(terminationOperation.Description.Contains("active agreed deal") && terminationOperation.Responses.ContainsKey("409"), "Swagger documents termination conflict");
var operation = swagger.Paths["/api/users/{userId}/public-profile"].Operations[OperationType.Get];
Check(operation.Security.Count == 1 && operation.Parameters.Single(x => x.Name == "role").Required,
    "Swagger describes authentication and required role");
await app.StopAsync();

var capture = new ProfileSqlCapture();
var sqlOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=unused.invalid;Database=ProfileTests;Integrated Security=true", o => o.UseNetTopologySuite())
    .AddInterceptors(new SuppressProfileConnection(), capture).Options;
await using (var db = new AppDbContext(sqlOptions))
{
    try { await new UserPublicProfileService(db).GetAsync(target, AppRoles.Deliverer, CancellationToken.None); }
    catch (CapturedProfileSqlException) { }
    Check(capture.Sql is not null && capture.Sql.Contains("[dbo].[vUserPublicProfile]") &&
        capture.Sql.Contains("LEFT JOIN [dbo].[vUserActivityStatistics]") && capture.Sql.Contains("[isAvailable]") &&
        capture.Sql.Contains("[roleCode]") && capture.Sql.Contains("[userId]"), "Actual SQL checks availability and role-scoped statistics");
    Check(capture.Parameters.Contains(target) && capture.Parameters.Contains(AppRoles.Deliverer), "Parameters are target BIGINT and role");
    foreach (var column in new[] { "[documentId]", "[phoneNumber]", "[emailAddress]", "[verificationId]", "[draftDealCount]",
        "[uniqueCounterpartyCount]", "[isAccountBlocked]", "[isRoleBlocked]", "[roleRegisteredAtUtc]" })
        Check(!capture.Sql!.Contains(column), $"Public query does not read {column}");
}
Console.WriteLine($"PASS: {checks} public profile assertions");

// Optional live verification, reads only the two views via the real provider and prints no profile data.
static async Task CheckLiveAsync()
{
    var connection = Environment.GetEnvironmentVariable("PASSBY_PROFILE_TEST_DB_CONNECTION")
        ?? throw new InvalidOperationException("Live test connection is missing.");
    var sqlOptions = new DbContextOptionsBuilder<AppDbContext>().UseSqlServer(connection, o => o.UseNetTopologySuite()).Options;
    await using var db = new AppDbContext(sqlOptions);
    var profiles = new UserPublicProfileService(db);
    var tested = 0;
    foreach (var role in AppRoles.All)
    {
        foreach (var hasRating in new[] { true, false })
        {
            var candidate = await db.UserPublicProfiles.AsNoTracking()
                .Where(x => x.IsAvailable == true && x.RoleCode == role && x.HasRating == hasRating)
                .Select(x => new { x.UserId, x.AverageRating, x.ReviewCount }).FirstOrDefaultAsync();
            if (candidate is null) continue;
            var actual = await profiles.GetAsync(candidate.UserId, role, CancellationToken.None);
            var statistics = await db.UserActivityStatistics.AsNoTracking()
                .Where(x => x.UserId == candidate.UserId && x.RoleCode == role)
                .Select(x => new { x.FulfilledDealCount, x.FailedDealCount, x.DealSuccessRatePercent }).SingleOrDefaultAsync();
            if (actual is null || actual.RoleCode != role || actual.IsVerified != true || actual.RegisteredAtUtc.Kind != DateTimeKind.Utc ||
                actual.Rating.HasRating != hasRating || actual.Rating.AverageRating != candidate.AverageRating ||
                actual.Rating.ReviewCount != candidate.ReviewCount || actual.Statistics?.FulfilledDealCount != statistics?.FulfilledDealCount ||
                actual.Statistics?.FailedDealCount != statistics?.FailedDealCount ||
                actual.Statistics?.DealSuccessRatePercent != statistics?.DealSuccessRatePercent)
                throw new Exception("Live public profile mapping failed.");
            tested++;
        }
        var unavailable = await db.UserPublicProfiles.AsNoTracking().Where(x => x.RoleCode == role && x.IsAvailable != true)
            .Select(x => (long?)x.UserId).FirstOrDefaultAsync();
        if (unavailable.HasValue)
        {
            if (await profiles.GetAsync(unavailable.Value, role, CancellationToken.None) is not null)
                throw new Exception("Unavailable live profile was visible.");
            tested++;
        }
        if (await profiles.GetAsync(long.MaxValue, role, CancellationToken.None) is not null)
            throw new Exception("Missing live profile was visible.");
        tested++;
    }
    Console.WriteLine($"PASS: {tested} read-only live profile cases");
}

sealed class ProfileTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.Entity<UserPublicProfile>().HasKey(x => new { x.UserId, x.RoleCode });
        modelBuilder.Entity<UserActivityStatistics>().HasKey(x => new { x.UserId, x.RoleCode });
    }
}
sealed class ProfileTestRoleStore : IRoleStore
{
    public Task<AccountRoles?> GetAccountRolesAsync(long userId, CancellationToken ct = default)
    {
        AccountRoles? result = userId == 1005 ? null : new AccountRoles(userId, userId == 1003, userId switch
        {
            1001 => [new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, false)],
            1002 => [new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, false)],
            1006 => [new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, true)],
            _ => []
        });
        return Task.FromResult(result);
    }
    public Task<bool> AddRoleAsync(long userId, string roleName, CancellationToken ct = default) =>
        throw new NotSupportedException();
}
sealed class CapturedProfileSqlException : Exception;
// Runs after MVC's automatic model validation and prevents the action from accessing a database.
sealed class TrustedRequestValidationProbe : IActionFilter
{
    public void OnActionExecuting(ActionExecutingContext context)
    {
        if (context.ActionDescriptor.RouteValues.TryGetValue("controller", out var controller) &&
            controller == "TrustedConnections" && context.ActionDescriptor.RouteValues["action"] == "Search")
        {
            var request = context.ActionArguments["request"] as PassByBack.DTO.Users.SearchTrustedUserRequest;
            context.Result = request?.PhoneNumber == "+380991234567" ? new NoContentResult() : new StatusCodeResult(500);
        }
        else if (controller == "TrustedConnections" && context.ActionDescriptor.RouteValues["action"] == "Create")
        {
            var request = context.ActionArguments["request"] as PassByBack.DTO.Users.CreateTrustedRequest;
            context.Result = request?.ReceiverUserId == 48 ? new NoContentResult() : new StatusCodeResult(500);
        }
    }
    public void OnActionExecuted(ActionExecutedContext context) { }
}
sealed class SuppressProfileConnection : DbConnectionInterceptor
{
    public override ValueTask<InterceptionResult> ConnectionOpeningAsync(DbConnection connection,
        ConnectionEventData eventData, InterceptionResult result, CancellationToken ct = default) =>
        ValueTask.FromResult(InterceptionResult.Suppress());
}
sealed class ProfileSqlCapture : DbCommandInterceptor
{
    public string? Sql { get; private set; }
    public List<object> Parameters { get; } = [];
    public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(DbCommand command,
        CommandEventData eventData, InterceptionResult<DbDataReader> result, CancellationToken ct = default)
    {
        Sql = command.CommandText;
        Parameters.AddRange(command.Parameters.Cast<DbParameter>().Select(p => p.Value!));
        throw new CapturedProfileSqlException();
    }
}
