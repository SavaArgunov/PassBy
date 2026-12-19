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
using Microsoft.OpenApi.Models;
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.Data;
using PassByBack.DTO.Users;
using PassByBack.Models.Views;
using PassByBack.Services;
using Swashbuckle.AspNetCore.Swagger;

// Standalone regression suite. By default uses in-memory views and captures generated SQL.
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
const long author = 5000000002L;
const long anonymousAuthor = 5000000003L;
const long firstReview = 5000000010L;
const long own = 1001;
var now = new DateTime(2026, 12, 15, 20, 0, 0, DateTimeKind.Utc).AddTicks(1234567);
var options = new DbContextOptionsBuilder<AppDbContext>().UseInMemoryDatabase(Guid.NewGuid().ToString()).Options;
await using (var seed = new ReviewTestDbContext(options))
{
    UserPublicProfile Profile(long id, string role, long count = 0, decimal? rating = null,
        bool verified = true, bool blocked = false) => new()
    {
        UserId = id, RoleCode = role, GivenName = "Example", FamilyName = "User", RegisteredAtUtc = now,
        IsVerified = verified, IsAvailable = verified && !blocked, IsRoleBlocked = blocked,
        AverageRating = rating, ReviewCount = count, HasRating = count > 0
    };
    UserReviewDetails Review(long id, long targetId, string targetRole, long authorId, string authorRole,
        byte rating, DateTime date, string? comment = null) => new()
    {
        ReviewId = id, TargetUserId = targetId, TargetRoleCode = targetRole, AuthorUserId = authorId,
        AuthorRoleCode = authorRole, Rating = rating, Comment = comment, CreatedAtUtc = date
    };
    seed.UserPublicProfiles.AddRange(
        Profile(target, AppRoles.Deliverer, 4, 3.75m),
        Profile(target, AppRoles.DeliveryRequester, 1, 2m),
        Profile(author, AppRoles.DeliveryRequester),
        Profile(author, AppRoles.Deliverer),
        Profile(anonymousAuthor, AppRoles.DeliveryRequester, blocked: true),
        Profile(anonymousAuthor, AppRoles.Deliverer), // other role is available; it must not identify the author
        Profile(own, AppRoles.Deliverer, 1, 5m, verified: false),
        Profile(own, AppRoles.DeliveryRequester, blocked: true),
        Profile(target + 3, AppRoles.Deliverer), // no reviews, available profile
        Profile(target + 4, AppRoles.Deliverer, blocked: true));
    seed.UserReviewDetails.AddRange(
        Review(firstReview, target, AppRoles.Deliverer, author, AppRoles.DeliveryRequester, 5, now, "Example review"),
        Review(firstReview + 1, target, AppRoles.Deliverer, anonymousAuthor, AppRoles.DeliveryRequester, 4, now),
        Review(firstReview + 2, target, AppRoles.Deliverer, author, AppRoles.DeliveryRequester, 3, now),
        Review(firstReview + 3, target, AppRoles.Deliverer, author, AppRoles.DeliveryRequester, 3, now.AddDays(-1)),
        Review(firstReview + 4, target, AppRoles.DeliveryRequester, author, AppRoles.Deliverer, 2, now),
        Review(firstReview + 5, own, AppRoles.Deliverer, author, AppRoles.DeliveryRequester, 5, now),
        Review(firstReview + 6, target + 4, AppRoles.Deliverer, author, AppRoles.DeliveryRequester, 1, now));
    await seed.SaveChangesAsync();
}

var key = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32));
var builder = WebApplication.CreateBuilder(new WebApplicationOptions
{
    EnvironmentName = "Testing",
    ApplicationName = typeof(UserReviewsController).Assembly.FullName
});
builder.Logging.ClearProviders();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Services.AddControllers().AddApplicationPart(typeof(UserReviewsController).Assembly);
builder.Services.AddSwaggerGen(o =>
{
    o.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme { Type = SecuritySchemeType.Http, Scheme = "bearer" });
    o.OperationFilter<PublicProfileOperationFilter>();
});
builder.Services.AddScoped<AppDbContext>(_ => new ReviewTestDbContext(options));
builder.Services.AddScoped<UserReviewsService>();
builder.Services.AddScoped<UserPublicProfileService>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
{
    o.MapInboundClaims = false;
    o.EventsType = typeof(AccountJwtBearerEvents);
    o.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true, ValidIssuer = "review-tests", ValidateAudience = true, ValidAudience = "review-tests",
        ValidateIssuerSigningKey = true, IssuerSigningKey = key, ValidateLifetime = true
    };
});
builder.Services.AddRoleAuthorization();
builder.Services.AddSingleton<IRoleStore, ReviewTestRoleStore>();
await using var app = builder.Build();
app.UseAuthentication();
app.UseAuthorization();
app.MapControllers();
await app.StartAsync();
using var client = new HttpClient
{
    BaseAddress = new Uri(app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single())
};

string Token(string subject, bool expired = false) => new JwtSecurityTokenHandler().WriteToken(new JwtSecurityToken(
    "review-tests", "review-tests", [new Claim("sub", subject)],
    expires: DateTime.UtcNow.AddMinutes(expired ? -10 : 10),
    signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256)));

async Task<JsonDocument> Get(long id, string query = "?role=Deliverer", string? actor = "1002",
    HttpStatusCode expected = HttpStatusCode.OK, string resource = "reviews", bool expired = false)
{
    using var request = new HttpRequestMessage(HttpMethod.Get, $"/api/users/{id}/{resource}" + query);
    if (actor is not null) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Token(actor, expired));
    using var response = await client.SendAsync(request);
    Check(response.StatusCode == expected, $"HTTP {query}: expected {expected}; got {response.StatusCode}");
    if (expected == HttpStatusCode.OK)
        Check(response.Headers.CacheControl?.NoStore == true, "Reviews must not cache profile visibility");
    var body = await response.Content.ReadAsStringAsync();
    return JsonDocument.Parse(string.IsNullOrEmpty(body) ? "{}" : body);
}
long[] Ids(JsonDocument json) => json.RootElement.GetProperty("items").EnumerateArray()
    .Select(x => x.GetProperty("reviewId").GetInt64()).ToArray();

using (var json = await Get(target, "?role=Deliverer&pageSize=2"))
{
    Check(Ids(json).SequenceEqual([firstReview + 2, firstReview + 1]), "Descending date and BIGINT ID tie break");
    var root = json.RootElement;
    Check(root.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[] { "hasMore", "items", "page", "pageSize", "rating" }),
        "Exact reviews envelope");
    Check(root.GetProperty("page").GetInt32() == 1 && root.GetProperty("pageSize").GetInt32() == 2 &&
        root.GetProperty("hasMore").GetBoolean(), "Page metadata");
    var rating = root.GetProperty("rating");
    Check(rating.GetProperty("averageRating").GetDecimal() == 3.75m && rating.GetProperty("reviewCount").GetInt64() == 4 &&
        rating.GetProperty("hasRating").GetBoolean(), "Full role rating, not page average or other role");
    var review = root.GetProperty("items")[0];
    Check(review.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[] { "author", "comment", "createdAtUtc", "rating", "reviewId" }),
        "Only public review fields, without deal or interaction IDs");
    Check(review.GetProperty("createdAtUtc").GetDateTime() == now && review.GetProperty("createdAtUtc").GetString()!.EndsWith('Z'),
        "Review timestamp UTC tick precision");
    var reviewer = review.GetProperty("author");
    Check(reviewer.EnumerateObject().Select(x => x.Name).Order().SequenceEqual(new[] { "familyName", "givenName", "roleCode", "userId" }) &&
        reviewer.GetProperty("userId").GetInt64() == author && reviewer.GetProperty("roleCode").GetString() == AppRoles.DeliveryRequester,
        "Author projected from current public role");
    var masked = root.GetProperty("items")[1];
    Check(masked.GetProperty("author").EnumerateObject().All(p => p.Value.ValueKind == JsonValueKind.Null) &&
        masked.GetProperty("comment").ValueKind == JsonValueKind.Null &&
        masked.GetProperty("rating").GetInt32() == 4, "Unavailable author anonymized, review preserved");
}
using (var json = await Get(target, "?role=Deliverer&pageSize=2&page=2"))
    Check(Ids(json).SequenceEqual([firstReview, firstReview + 3]) && !json.RootElement.GetProperty("hasMore").GetBoolean(),
        "Stable next descending page");
using (var json = await Get(target, "?role=Deliverer&sortBy=dateAsc&pageSize=2"))
    Check(Ids(json).SequenceEqual([firstReview + 3, firstReview]) && json.RootElement.GetProperty("hasMore").GetBoolean(),
        "Ascending chronological order and ID tie break");
using (var json = await Get(target, "?role=Deliverer&sortBy=dateAsc&pageSize=2&page=2"))
    Check(Ids(json).SequenceEqual([firstReview + 1, firstReview + 2]), "Stable next ascending page");
using (var json = await Get(target, "?role=Deliverer&page=10&pageSize=2"))
    Check(Ids(json).Length == 0 && !json.RootElement.GetProperty("hasMore").GetBoolean() &&
        json.RootElement.GetProperty("rating").GetProperty("reviewCount").GetInt64() == 4, "Out-of-range page retains full rating");
using (var json = await Get(target, "?role=deliveryrequester"))
    Check(Ids(json).SequenceEqual([firstReview + 4]) && json.RootElement.GetProperty("rating").GetProperty("averageRating").GetDecimal() == 2m &&
        json.RootElement.GetProperty("pageSize").GetInt32() == 20, "Requested role only with defaults");
using (var json = await Get(target + 3))
    Check(Ids(json).Length == 0 && !json.RootElement.GetProperty("hasMore").GetBoolean() &&
        json.RootElement.GetProperty("rating").GetProperty("averageRating").ValueKind == JsonValueKind.Null &&
        json.RootElement.GetProperty("rating").GetProperty("reviewCount").GetInt64() == 0 &&
        !json.RootElement.GetProperty("rating").GetProperty("hasRating").GetBoolean(), "No reviews and null aggregate");
using (var json = await Get(own, actor: "1001"))
    Check(Ids(json).SequenceEqual([firstReview + 5]) && json.RootElement.GetProperty("rating").GetProperty("averageRating").GetDecimal() == 5m,
        "Owner of active role can view own reputation without verification");
using (await Get(own, actor: "1002", expected: HttpStatusCode.NotFound)) { }
using (await Get(own, "?role=DeliveryRequester", actor: "1001", expected: HttpStatusCode.NotFound)) { }
using (await Get(own, actor: "1001", expected: HttpStatusCode.NotFound, resource: "public-profile")) { }
using (var json = await Get(target, resource: "public-profile"))
    Check(json.RootElement.GetProperty("rating").GetProperty("reviewCount").GetInt64() == 4 &&
        json.RootElement.GetProperty("rating").GetProperty("averageRating").GetDecimal() == 3.75m, "Existing public profile rating unchanged");
using (await Get(target + 4, expected: HttpStatusCode.NotFound)) { }
using (await Get(target + 3, "?role=DeliveryRequester", expected: HttpStatusCode.NotFound)) { }
using (await Get(long.MaxValue, expected: HttpStatusCode.NotFound)) { }
foreach (var query in new[] { "", "?role=All", "?role=Deliverer&sortBy=unknown", "?role=Deliverer&page=0",
    "?role=Deliverer&page=1000001", "?role=Deliverer&pageSize=0", "?role=Deliverer&pageSize=101" })
    using (await Get(target, query, expected: HttpStatusCode.BadRequest)) { }
foreach (var actor in new[] { null, "1003", "1005", "bad-subject", "0" })
    using (await Get(target, actor: actor, expected: HttpStatusCode.Unauthorized)) { }
using (await Get(target, expired: true, expected: HttpStatusCode.Unauthorized)) { }
foreach (var actor in new[] { "1004", "1006" })
    using (await Get(target, actor: actor, expected: HttpStatusCode.Forbidden)) { }
var swagger = app.Services.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
var operation = swagger.Paths["/api/users/{userId}/reviews"].Operations[OperationType.Get];
Check(operation.Security.Count == 1 && operation.Parameters.Single(x => x.Name == "role").Required,
    "Swagger describes authentication and required role");
await app.StopAsync();

var capture = new ReviewSqlCapture();
var sqlOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=unused.invalid;Database=ReviewTests;Integrated Security=true", o => o.UseNetTopologySuite())
    .AddInterceptors(new SuppressReviewConnection(), capture).Options;
await using (var db = new AppDbContext(sqlOptions))
{
    var service = new UserReviewsService(db);
    try { await service.GetAsync(1002, target, AppRoles.Deliverer, 2, 2, false, CancellationToken.None); }
    catch (CapturedReviewSqlException) { }
    Check(capture.Sql is not null && capture.Sql.Contains("[dbo].[vUserPublicProfile]") &&
        capture.Sql.Contains("[dbo].[vUserReviewDetails]") && capture.Sql.Contains("[isAvailable]") &&
        capture.Sql.Contains("[targetRoleCode]") && capture.Sql.Contains("[targetUserId]"), "Actual SQL checks target visibility and review role");
    Check(capture.Sql!.Contains("OFFSET") && capture.Sql.Contains("FETCH NEXT") && capture.Sql.Contains("[createdAtUtc] DESC") &&
        capture.Sql.Contains("[reviewId] DESC"), "SQL performs pagination and deterministic descending order");
    Check(capture.Parameters.Contains(target) && capture.Parameters.Contains(AppRoles.Deliverer) &&
        capture.Parameters.Contains(2) && capture.Parameters.Contains(3), "Parameterized user, role, offset and pageSize+1");
    foreach (var column in new[] { "[negotiationId]", "[interactionContextId]", "[documentId]", "[phoneNumber]", "[emailAddress]" })
        Check(!capture.Sql!.Contains(column), $"No sensitive column selected: {column}");
    try { await service.GetAsync(own, own, AppRoles.Deliverer, 1, 2, true, CancellationToken.None); }
    catch (CapturedReviewSqlException) { }
    Check(capture.Sql!.Contains("[isAccountBlocked]") && capture.Sql.Contains("[isRoleBlocked]"), "Own role access uses active account and role");
}
Console.WriteLine($"PASS: {checks} review assertions");

// Live check is explicitly opt-in. It runs SELECT only and prints no review text or identities.
static async Task CheckLiveAsync()
{
    var connection = Environment.GetEnvironmentVariable("PASSBY_REVIEW_TEST_DB_CONNECTION")
        ?? throw new InvalidOperationException("Live test connection is missing.");
    var options = new DbContextOptionsBuilder<AppDbContext>().UseSqlServer(connection, o => o.UseNetTopologySuite()).Options;
    await using var db = new AppDbContext(options);
    var service = new UserReviewsService(db);
    var tested = 0;
    foreach (var role in AppRoles.All)
    {
        var candidate = await db.UserPublicProfiles.AsNoTracking()
            .Where(p => p.RoleCode == role && p.IsAvailable == true && p.ReviewCount >= 2)
            .Select(p => new { p.UserId, p.AverageRating, p.ReviewCount }).FirstOrDefaultAsync();
        if (candidate is not null)
        {
            var expected = await db.UserReviewDetails.AsNoTracking()
                .Where(r => r.TargetUserId == candidate.UserId && r.TargetRoleCode == role)
                .OrderByDescending(r => r.CreatedAtUtc).ThenByDescending(r => r.ReviewId)
                .Select(r => r.ReviewId).Take(2).ToListAsync();
            var page1 = await service.GetAsync(0, candidate.UserId, role, 1, 1, false, CancellationToken.None);
            var page2 = await service.GetAsync(0, candidate.UserId, role, 2, 1, false, CancellationToken.None);
            if (page1 is null || page2 is null || !page1.HasMore || page1.Rating.AverageRating != candidate.AverageRating ||
                page1.Rating.ReviewCount != candidate.ReviewCount || page1.Items.Single().CreatedAtUtc.Kind != DateTimeKind.Utc ||
                !page1.Items.Concat(page2.Items).Select(x => x.ReviewId).SequenceEqual(expected))
                throw new Exception("Live role rating, pagination or date mapping mismatch.");
            var reviewer = await db.UserReviewDetails.AsNoTracking().Where(r => r.ReviewId == expected[0])
                .Select(r => new { r.AuthorUserId, r.AuthorRoleCode }).SingleAsync();
            var publicAuthor = await db.UserPublicProfiles.AsNoTracking()
                .Where(p => p.UserId == reviewer.AuthorUserId && p.RoleCode == reviewer.AuthorRoleCode && p.IsAvailable == true)
                .Select(p => new { p.UserId, p.RoleCode, p.GivenName, p.FamilyName }).SingleOrDefaultAsync();
            var actualAuthor = page1.Items.Single().Author;
            if (actualAuthor.UserId != publicAuthor?.UserId || actualAuthor.RoleCode != publicAuthor?.RoleCode ||
                actualAuthor.GivenName != publicAuthor?.GivenName || actualAuthor.FamilyName != publicAuthor?.FamilyName)
                throw new Exception("Live public author projection mismatch.");
            tested++;
            var ascending = await service.GetAsync(0, candidate.UserId, role, 1, 1, true, CancellationToken.None);
            var oldest = await db.UserReviewDetails.AsNoTracking().Where(r => r.TargetUserId == candidate.UserId &&
                r.TargetRoleCode == role).OrderBy(r => r.CreatedAtUtc).ThenBy(r => r.ReviewId).Select(r => r.ReviewId).FirstAsync();
            if (ascending is null || ascending.Items.Single().ReviewId != oldest) throw new Exception("Live ascending order mismatch.");
            tested += 3;
        }
        var empty = await db.UserPublicProfiles.AsNoTracking().Where(p => p.RoleCode == role && p.IsAvailable == true && !p.HasRating)
            .Select(p => (long?)p.UserId).FirstOrDefaultAsync();
        if (empty.HasValue)
        {
            var page = await service.GetAsync(0, empty.Value, role, 1, 20, false, CancellationToken.None);
            if (page is null || page.Items.Count != 0 || page.Rating.HasRating || page.Rating.AverageRating is not null ||
                page.Rating.ReviewCount != 0 || page.HasMore) throw new Exception("Live zero-review mapping mismatch.");
            tested++;
        }
        var unverified = await db.UserPublicProfiles.AsNoTracking()
            .Where(p => p.RoleCode == role && !p.IsAccountBlocked && !p.IsRoleBlocked && p.IsAvailable != true)
            .Select(p => new { p.UserId, p.AverageRating, p.ReviewCount, p.HasRating }).FirstOrDefaultAsync();
        if (unverified is not null)
        {
            var own = await service.GetAsync(unverified.UserId, unverified.UserId, role, 1, 1, false, CancellationToken.None);
            if (await service.GetAsync(0, unverified.UserId, role, 1, 1, false, CancellationToken.None) is not null ||
                own is null || own.Rating.AverageRating != unverified.AverageRating ||
                own.Rating.ReviewCount != unverified.ReviewCount || own.Rating.HasRating != unverified.HasRating)
                throw new Exception("Live own/foreign visibility mismatch.");
            tested += 2;
        }
        if (await service.GetAsync(0, long.MaxValue, role, 1, 20, false, CancellationToken.None) is not null)
            throw new Exception("Missing live profile was visible.");
        tested++;
    }
    Console.WriteLine($"PASS: {tested} read-only live review cases");
}

sealed class ReviewTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.Entity<UserPublicProfile>().HasKey(p => new { p.UserId, p.RoleCode });
        modelBuilder.Entity<UserReviewDetails>().HasKey(r => r.ReviewId);
    }
}
sealed class ReviewTestRoleStore : IRoleStore
{
    public Task<AccountRoles?> GetAccountRolesAsync(long userId, CancellationToken ct = default)
    {
        AccountRoles? result = userId == 1005 ? null : new AccountRoles(userId, userId == 1003, userId switch
        {
            1001 => [new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, false),
                new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, true)],
            1002 => [new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, false)],
            1006 => [new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, true)],
            _ => []
        });
        return Task.FromResult(result);
    }
    public Task<bool> AddRoleAsync(long userId, string roleName, CancellationToken ct = default) =>
        throw new NotSupportedException();
}
sealed class CapturedReviewSqlException : Exception;
sealed class SuppressReviewConnection : DbConnectionInterceptor
{
    public override ValueTask<InterceptionResult> ConnectionOpeningAsync(DbConnection connection,
        ConnectionEventData eventData, InterceptionResult result, CancellationToken ct = default) =>
        ValueTask.FromResult(InterceptionResult.Suppress());
}
sealed class ReviewSqlCapture : DbCommandInterceptor
{
    public string? Sql { get; private set; }
    public List<object> Parameters { get; } = [];
    public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(DbCommand command,
        CommandEventData eventData, InterceptionResult<DbDataReader> result, CancellationToken ct = default)
    {
        Sql = command.CommandText;
        Parameters.Clear();
        Parameters.AddRange(command.Parameters.Cast<DbParameter>().Select(p => p.Value!));
        throw new CapturedReviewSqlException();
    }
}
