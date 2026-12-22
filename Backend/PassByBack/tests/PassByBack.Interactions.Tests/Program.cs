using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.DTO.Interactions;
using PassByBack.Services;
using Swashbuckle.AspNetCore.Swagger;

var checks = 0;
void Check(bool ok, string description) { if (!ok) throw new Exception(description); checks++; }
var key = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32));
var builder = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Testing", ApplicationName = typeof(InteractionsController).Assembly.FullName });
builder.Logging.ClearProviders();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Services.AddControllers().AddApplicationPart(typeof(InteractionsController).Assembly);
builder.Services.AddSwaggerGen(o => o.OperationFilter<InteractionOperationFilter>());
builder.Services.AddSingleton<IInteractionService, FakeInteractions>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o => {
    o.MapInboundClaims = false;
    o.EventsType = typeof(AccountJwtBearerEvents);
    o.TokenValidationParameters = new TokenValidationParameters { ValidateIssuer = true, ValidIssuer = "test", ValidateAudience = true, ValidAudience = "test", ValidateIssuerSigningKey = true, IssuerSigningKey = key, ValidateLifetime = true };
});
builder.Services.AddRoleAuthorization();
builder.Services.AddSingleton<IRoleStore, TestRoleStore>();
await using var app = builder.Build();
app.UseAuthentication(); app.UseAuthorization(); app.MapControllers();
await app.StartAsync();
using var client = new HttpClient { BaseAddress = new Uri(app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single()) };
void Authenticate(long id) {
    var token = new JwtSecurityTokenHandler().WriteToken(new JwtSecurityToken("test", "test", [new Claim("sub", id.ToString())], expires: DateTime.UtcNow.AddMinutes(5), signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256)));
    client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
}
async Task Expect(HttpResponseMessage response, HttpStatusCode expected, string description) {
    using (response) Check(response.StatusCode == expected, $"{description}: got {response.StatusCode} ({await response.Content.ReadAsStringAsync()})");
}
await Expect(await client.GetAsync("/api/interactions/100"), HttpStatusCode.Unauthorized, "JWT required");
Authenticate(48);
await Expect(await client.GetAsync("/api/interactions?direction=sideways"), HttpStatusCode.BadRequest, "invalid direction");
await Expect(await client.GetAsync("/api/interactions?direction=incoming&page=0"), HttpStatusCode.BadRequest, "invalid page");
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "Deliverer", initiatorOrderId = 0, targetOrderId = 213 }), HttpStatusCode.BadRequest, "invalid own order");
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "bad", initiatorOrderId = 207, targetOrderId = 213 }), HttpStatusCode.BadRequest, "invalid role");
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "DeliveryRequester", initiatorOrderId = 207, targetOrderId = 213 }), HttpStatusCode.Forbidden, "caller lacks requested role");
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "Deliverer", initiatorOrderId = 207, targetOrderId = 213, actorUserId = 19 }), HttpStatusCode.BadRequest, "actor cannot be supplied in JSON");
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "Deliverer", initiatorOrderId = 999, targetOrderId = 213 }), HttpStatusCode.Conflict, "unavailable orders");
using (var response = await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "Deliverer", initiatorOrderId = 207, targetOrderId = 213 })) {
    Check(response.StatusCode == HttpStatusCode.Created && response.Headers.Location?.ToString().EndsWith("/api/interactions/100") == true, "creation returns 201 and location");
    var body = await response.Content.ReadFromJsonAsync<InteractionResponse>();
    Check(body is { InteractionContextId: 100, InteractionStatusCode: "Unilateral", RequestInitiatorCode: "Deliverer" }, "initial state and ID returned");
}
await Expect(await client.PostAsync("/api/interactions/100/accept", null), HttpStatusCode.Forbidden, "initiator cannot accept");
await Expect(await client.PostAsync("/api/interactions/100/reject", null), HttpStatusCode.Forbidden, "initiator cannot reject");
using (var response = await client.GetAsync("/api/interactions?direction=outgoing")) {
    var body = await response.Content.ReadFromJsonAsync<InteractionPage>();
    Check(response.StatusCode == HttpStatusCode.OK && body?.Items.Single().InteractionContextId == 100, "initiator sees outgoing request");
}
Authenticate(80);
await Expect(await client.GetAsync("/api/interactions/100"), HttpStatusCode.NotFound, "outsider cannot read");
await Expect(await client.PostAsync("/api/interactions/100/accept", null), HttpStatusCode.NotFound, "outsider cannot accept");
Authenticate(19);
using (var response = await client.GetAsync("/api/interactions?direction=incoming")) {
    var body = await response.Content.ReadFromJsonAsync<InteractionPage>();
    Check(response.StatusCode == HttpStatusCode.OK && body?.Items.Single().InteractionContextId == 100, "target sees incoming request");
}
using (var response = await client.PostAsync("/api/interactions/100/accept", null)) {
    var body = await response.Content.ReadFromJsonAsync<InteractionResponse>();
    Check(response.StatusCode == HttpStatusCode.OK && body?.InteractionStatusCode == "Mutual", "target acceptance");
}
await Expect(await client.PostAsync("/api/interactions/100/accept", null), HttpStatusCode.Conflict, "repeat acceptance");
await Expect(await client.PostAsync("/api/interactions/100/reject", null), HttpStatusCode.Conflict, "cannot reject mutual interaction");
Authenticate(48);
await Expect(await client.PostAsJsonAsync("/api/interactions", new { requestInitiatorCode = "Deliverer", initiatorOrderId = 207, targetOrderId = 213 }), HttpStatusCode.Created, "create another test interaction");
Authenticate(19);
using (var response = await client.PostAsync("/api/interactions/101/reject", null)) {
    var body = await response.Content.ReadFromJsonAsync<InteractionResponse>();
    Check(response.StatusCode == HttpStatusCode.OK && body?.InteractionStatusCode == "Rejected", "target rejection");
}
await Expect(await client.PostAsync("/api/interactions/101/reject", null), HttpStatusCode.Conflict, "repeat rejection");
Check(InteractionExceptionFilter.MapSqlError(51041).Status == 409 && InteractionExceptionFilter.MapSqlError(51043).Status == 409 && InteractionExceptionFilter.MapSqlError(51020).Status == 400 && InteractionExceptionFilter.MapSqlError(99999).Status == 500, "SQL error mapping");
var swagger = app.Services.GetRequiredService<ISwaggerProvider>().GetSwagger("v1");
Check(swagger.Paths.ContainsKey("/api/interactions") && swagger.Paths.ContainsKey("/api/interactions/{interactionId}/accept") && swagger.Paths.ContainsKey("/api/interactions/{interactionId}/reject"), "Swagger contains routes");
await app.StopAsync();
Console.WriteLine($"PASS: {checks} interaction assertions (fake storage; no DB writes)");

sealed class FakeInteractions : IInteractionService {
    private readonly Dictionary<long, InteractionResponse> rows = new();
    private long next = 100;
    public Task<InteractionResponse?> CreateAsync(long actor, string role, long ownOrder, long targetOrder, CancellationToken ct) {
        if (actor != 48 || role != "Deliverer" || ownOrder != 207 || targetOrder != 213) return Task.FromResult<InteractionResponse?>(null);
        var row = new InteractionResponse(next++, 207, 213, role, "Unilateral"); rows.Add(row.InteractionContextId, row); return Task.FromResult<InteractionResponse?>(row);
    }
    public Task<VisibleInteraction?> GetAsync(long actor, long id, CancellationToken ct) => Task.FromResult(rows.TryGetValue(id, out var row) && actor is 19 or 48 ? new VisibleInteraction(row, actor == 48 ? "Deliverer" : "DeliveryRequester") : null);
    public Task<InteractionPage> ListPendingAsync(long actor, bool deliverer, bool requester, bool incoming, int page, int pageSize, CancellationToken ct) {
        var matches = rows.Values.Where(x => x.InteractionStatusCode == "Unilateral" && ((actor == 48 && deliverer && !incoming) || (actor == 19 && requester && incoming))).OrderByDescending(x => x.InteractionContextId).ToList();
        return Task.FromResult(new InteractionPage(matches.Skip((page - 1) * pageSize).Take(pageSize).ToList(), page, pageSize, matches.Count > page * pageSize));
    }
    public Task<InteractionResponse> RespondAsync(long actor, VisibleInteraction current, bool accept, CancellationToken ct) {
        var updated = current.Interaction with { InteractionStatusCode = accept ? "Mutual" : "Rejected" }; rows[updated.InteractionContextId] = updated; return Task.FromResult(updated);
    }
}
sealed class TestRoleStore : IRoleStore {
    public Task<AccountRoles?> GetAccountRolesAsync(long id, CancellationToken ct = default) => Task.FromResult<AccountRoles?>(new AccountRoles(id, false, id switch {
        48 => [new RoleRecord(AppRoles.Deliverer, DateTime.UtcNow, false)],
        19 or 80 => [new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, false)],
        _ => []
    }));
    public Task<bool> AddRoleAsync(long userId, string roleName, CancellationToken ct = default) => throw new NotSupportedException();
}
