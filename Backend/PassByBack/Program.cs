using System.Text;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using PassByBack.Authorization;
using PassByBack.Data;
using PassByBack.Models.Entities;
using PassByBack.Services;
using PassByBack.Services.Chat;
using PassByBack.Services.Deals;
using PassByBack.Services.Routing;
using PassByBack.Services.Search;
using PassByBack.Services.Verification;

var builder = WebApplication.CreateBuilder(args);

Console.WriteLine($"Environment: {builder.Environment.EnvironmentName}");
Console.WriteLine($"UserSecrets ID: {builder.Environment.ApplicationName}");
Console.WriteLine(
    $"JWT key found: {!string.IsNullOrWhiteSpace(builder.Configuration["Jwt:Key"])}"
);


builder.Services.AddControllers();

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(options =>
{
    options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT"
    });
    options.OperationFilter<PassByBack.Controllers.StatisticsOperationFilter>();
    options.OperationFilter<PassByBack.Controllers.PublicProfileOperationFilter>();
    options.OperationFilter<PassByBack.Controllers.TrustedConnectionOperationFilter>();
    options.OperationFilter<PassByBack.Controllers.InteractionOperationFilter>();
    options.OperationFilter<PassByBack.Controllers.PhoneInvitationOperationFilter>();
});


builder.Services.AddDbContext<AppDbContext>(options =>
    options.UseSqlServer(
        builder.Configuration.GetConnectionString("DefaultConnection"),
        sqlOptions => sqlOptions.UseNetTopologySuite()
    )
);



var jwtKey = builder.Configuration["Jwt:Key"]
             ?? throw new InvalidOperationException("JWT key is missing");

if (Encoding.UTF8.GetByteCount(jwtKey) < 32)
{
    throw new InvalidOperationException("JWT key is too short");
}

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.EventsType = typeof(AccountJwtBearerEvents);

        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = builder.Configuration["Jwt:Issuer"],

            ValidateAudience = true,
            ValidAudience = builder.Configuration["Jwt:Audience"],

            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(
                Encoding.UTF8.GetBytes(jwtKey)
            ),

            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30)
        };
    });

builder.Services.AddAuthorization();
builder.Services.AddRoleAuthorization();
builder.Services.AddRateLimiter(PhoneSearchRateLimit.Configure);

builder.Services.AddScoped<AuthService>();
builder.Services.AddScoped<AccountCredentialsService>();
builder.Services.AddScoped<UserStatisticsService>();
builder.Services.AddScoped<UserPublicProfileService>();
builder.Services.AddScoped<UserReviewsService>();
builder.Services.AddScoped<TrustedConnectionsService>();
builder.Services.AddScoped<IInteractionService, InteractionService>();
builder.Services.AddScoped<DelivererOrderService>();
builder.Services.Configure<RoutingOptions>(builder.Configuration.GetSection(RoutingOptions.SectionName));
builder.Services.AddHttpClient<IRouteProvider, OsrmRouteProvider>((services, client) =>
{
    var routing = services.GetRequiredService<Microsoft.Extensions.Options.IOptions<RoutingOptions>>().Value;
    client.BaseAddress = new Uri(routing.BaseUrl.TrimEnd('/') + "/");
    client.Timeout = TimeSpan.FromSeconds(routing.TimeoutSeconds);
});
builder.Services.AddScoped<RouteIncompatibilityCalculator>();
builder.Services.AddScoped<CompatibleOrderSearchService>();
builder.Services.AddScoped<ChatService>();
builder.Services.AddScoped<DealService>();
builder.Services.AddScoped<SimPaymentService>();
builder.Services.AddScoped<DealConfirmationService>();
builder.Services.AddScoped<DeliveryStageService>();
builder.Services.AddScoped<DeliveryCompletionService>();
builder.Services.AddSingleton(DealConfirmationCodes.FromConfiguration(builder.Configuration));

var verificationConnection = builder.Configuration.GetConnectionString("DefaultConnection");


var vercelEnvironment = builder.Configuration["VERCEL_ENV"];

var isVercelPreview = vercelEnvironment == "preview";

var isLocalDevelopment =
    vercelEnvironment is null &&
    builder.Environment.IsDevelopment();

var isMockBankDatabaseAllowed =
    (isLocalDevelopment &&
     VerificationSettings.UsesLocalDatabase(
         verificationConnection))
    ||
    ((isLocalDevelopment || isVercelPreview) &&
     VerificationSettings.UsesAzureTestDatabase(
         verificationConnection,
         builder.Configuration["Verification:MockBank:AzureTestServer"],
         builder.Configuration["Verification:MockBank:AzureTestDatabase"]));

var mockBankEnabled =
    builder.Configuration.GetValue<bool>(
        "Verification:MockBank:Enabled")
    && isMockBankDatabaseAllowed;

var successValidity = builder.Configuration.GetValue("Verification:SuccessValidity", TimeSpan.FromDays(30));
if (successValidity <= TimeSpan.Zero)
{
    throw new InvalidOperationException("Verification:SuccessValidity must be positive.");
}

builder.Services.AddSingleton(new VerificationSettings(mockBankEnabled, successValidity));
builder.Services.AddSingleton<MockBank>();
builder.Services.AddScoped<VerificationService>();

builder.Services
    .AddScoped<IPasswordHasher<UserAccount>,
        PasswordHasher<UserAccount>>();

builder.Services.AddCors(options =>
{
    options.AddPolicy("Frontend", policy =>
    {
        policy.AllowAnyOrigin()
            .AllowAnyMethod()
            .AllowAnyHeader();
    });
});

var app = builder.Build();

app.UseCors("Frontend");

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();

    Console.WriteLine(
        await db.Database.CanConnectAsync()
            ? "Database connected!"
            : "Database connection failed!"
    );
}

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider
        .GetRequiredService<AppDbContext>();

    bool connected = await db.Database.CanConnectAsync();

    Console.WriteLine($"Connected: {connected}");

    if (connected)
    {
        int usersCount = await db.UserAccounts.CountAsync();
        Console.WriteLine($"Users count: {usersCount}");
    }
}

if (app.Environment.IsDevelopment() ||
    builder.Configuration["VERCEL_ENV"] == "preview")
{
    app.UseSwagger();
    app.UseSwaggerUI();
}

app.UseHttpsRedirection();

app.UseCors("AllowAll");

app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();

app.MapControllers();

app.MapGet("/api/health/db", async (
    AppDbContext db,
    CancellationToken cancellationToken) =>
{
    try
    {
        bool hasUsers = await db.UserAccounts
            .AnyAsync(cancellationToken);

        return Results.Ok(new
        {
            status = "OK",
            database = "Connected",
            userAccountTable = "Accessible",
            hasUsers
        });
    }
    catch (Exception ex)
    {
        app.Logger.LogError(ex, "Database health check failed");

        return Results.Problem(
            title: "Database connection failed",
            statusCode: 503
        );
    }
});

app.Run();
