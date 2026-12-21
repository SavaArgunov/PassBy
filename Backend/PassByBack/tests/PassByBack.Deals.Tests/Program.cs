using System.ComponentModel.DataAnnotations;
using System.Data.Common;
using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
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
using PassByBack.Authorization;
using PassByBack.Controllers;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using PassByBack.Services.Deals;

// Standalone regression suite. Uses in-memory views and captures translated SQL without connecting.
var checks = 0;
void Check(bool valid, string description)
{
    if (!valid) throw new Exception(description);
    checks++;
}

async Task ExpectError(Func<Task> action, DealError error)
{
    try { await action(); }
    catch (DealException ex)
    {
        Check(ex.Error == error, $"Expected {error.Code}; got {ex.Error.Code}");
        return;
    }
    throw new Exception($"Expected {error.Code}");
}

const long dealId = 5000000001L;
const long deliverer = 5000000002L;
const long requester = 5000000003L;
const long recipient = 5000000004L;
const long revision = 5000000010L;
var now = new DateTime(2026, 12, 15, 20, 0, 0, DateTimeKind.Utc);
var options = new DbContextOptionsBuilder<AppDbContext>().UseInMemoryDatabase(Guid.NewGuid().ToString()).Options;
await using var db = new DealTestDbContext(options);
var deal = new CollaborativeDealDetails
{
    NegotiationId = dealId, InteractionContextId = 12, DelivererIntentId = 13, DeliveryRequesterIntentId = 14,
    AuthorDelivererUserId = deliverer, AuthorDeliveryRequesterUserId = requester,
    CreatedAtUtc = now.AddMinutes(-1), LatestRevisionId = revision, TermsRevision = 3,
    LastProposedByUserId = requester, LastProposedAtUtc = now, DeliveryRequesterAccepted = true,
    Currency = "UAH", DealExecutionStatusCode = "Draft", IsActive = true,
    SenderParticipantId = 50, ReceiverParticipantId = 60, SenderParticipantStatusCode = "Active",
    ReceiverParticipantStatusCode = "Active", AreDeliveryParticipantsActive = true
};
db.CollaborativeDealDetails.Add(deal);
db.DealParticipantDetails.AddRange(
    new DealParticipantDetails { NegotiationId = dealId, ParticipantId = 50, UserId = requester,
        ParticipantRoleCode = "Sender", ParticipantStatusCode = "Active" },
    new DealParticipantDetails { NegotiationId = dealId, ParticipantId = 60, UserId = recipient,
        ParticipantRoleCode = "Receiver", ParticipantStatusCode = "Active" });
var incomplete = new CollaborativeDealDetails
{
    NegotiationId = dealId + 1, InteractionContextId = 22, DelivererIntentId = 23, DeliveryRequesterIntentId = 24,
    AuthorDelivererUserId = deliverer, AuthorDeliveryRequesterUserId = requester, CreatedAtUtc = now,
    Currency = "UAH", DealExecutionStatusCode = "Draft", IsActive = true, TermsRevision = 1,
    LatestRevisionId = revision + 1, LastProposedByUserId = deliverer, DelivererAccepted = true
};
db.CollaborativeDealDetails.Add(incomplete);
await db.SaveChangesAsync();
var deals = new DealService(db);
var codes = new DealConfirmationCodes(RandomNumberGenerator.GetBytes(32));
var confirmations = new DealConfirmationService(db, deals, codes);
var stages = new DeliveryStageService(db, deals, codes);
var completions = new DeliveryCompletionService(stages);
var ct = CancellationToken.None;

var response = await deals.GetAsync(requester, dealId, ct);
Check(response is { DealId: dealId, LatestRevisionId: revision, TermsRevision: 3 }, "BIGINT IDs and revision mapping");
Check(response!.Participants.ReceiverUserId == recipient && response.Terms.ReceiverParticipantId == 60, "Participant and user IDs differ");
Check(response.Terms.FinalPriceWithoutCommission is null && response.Payment.RelevantCommissionRate is null,
    "Missing draft terms and historical commission remain null");
Check((await deals.GetAsync(recipient, dealId, ct))!.MyRoles.SequenceEqual(["Receiver"]), "Active recipient can see deal");
Check(await deals.GetAsync(100, dealId, ct) is null, "Unrelated user cannot see deal");
Check(await deals.GetAsync(recipient, incomplete.NegotiationId, ct) is null, "Unassigned recipient cannot see another deal");
Check((await deals.GetAllAsync(deliverer, true, ct)).Count == 2, "List includes incomplete drafts with no participants");
Check((await deals.GetAsync(deliverer, incomplete.NegotiationId, ct))!.Terms.SenderParticipantId is null,
    "Left join retains partial negotiation");

// Participant confirmation state API and the approval restriction.
var participants = await deals.GetParticipantsAsync(deliverer, dealId, ct);
Check(participants is { AreAllConfirmed: true } && participants.Sender!.UserId == requester &&
      participants.Receiver!.UserId == recipient && participants.UnconfirmedRoles.Count == 0, "Confirmed participants state");
var phoneDeal = new CollaborativeDealDetails
{
    NegotiationId = dealId + 2, InteractionContextId = 32, DelivererIntentId = 33, DeliveryRequesterIntentId = 34,
    AuthorDelivererUserId = deliverer, AuthorDeliveryRequesterUserId = requester, CreatedAtUtc = now,
    Currency = "UAH", DealExecutionStatusCode = "Draft", IsActive = true, TermsRevision = 1,
    LatestRevisionId = revision + 2, LastProposedByUserId = requester, DeliveryRequesterAccepted = true,
    SenderParticipantId = 70, ReceiverParticipantId = 71, SenderParticipantStatusCode = "Active",
    ReceiverParticipantStatusCode = "Pending"
};
db.CollaborativeDealDetails.Add(phoneDeal);
db.DealParticipantDetails.AddRange(
    new DealParticipantDetails { NegotiationId = phoneDeal.NegotiationId, ParticipantId = 70, UserId = requester,
        ParticipantRoleCode = "Sender", ParticipantStatusCode = "Active", ParticipantSourceCode = "DeliveryRequester",
        IsDeliveryRequester = true },
    new DealParticipantDetails { NegotiationId = phoneDeal.NegotiationId, ParticipantId = 71,
        ParticipantRoleCode = "Receiver", ParticipantStatusCode = "Pending", ParticipantSourceCode = "PhoneParticipant",
        PhoneParticipantId = 9, PhoneNumber = "+380991234567" });
db.DealPhoneParticipantDetails.Add(new DealPhoneParticipantDetails
{
    PhoneParticipantId = 9, PhoneNumber = "+380991234567", CreatedAtUtc = now, RequestedByUserId = requester,
    ParticipantStatusCode = "Pending"
});
await db.SaveChangesAsync();
var pending = await deals.GetParticipantsAsync(requester, phoneDeal.NegotiationId, ct);
Check(!pending.AreAllConfirmed && pending.UnconfirmedRoles.SequenceEqual(["Receiver"]) &&
      pending.Receiver!.StatusCode == "Pending" && !pending.Receiver.IsConfirmed, "Pending phone participant state");
Check(pending.Receiver!.PhoneNumber == "+380991234567", "Requester sees the full invited phone number");
Check((await deals.GetParticipantsAsync(deliverer, phoneDeal.NegotiationId, ct)).Receiver!.PhoneNumber == "+380*******67",
    "Courier sees a masked phone number");
await ExpectError(() => deals.GetParticipantsAsync(100, phoneDeal.NegotiationId, ct), DealErrors.DealNotFound);
Check((await deals.GetPhoneParticipantAsync(requester, 9, ct)) is { StatusCode: "Pending", IsConfirmed: false },
    "Phone participant status for its inviter");
await ExpectError(() => deals.GetPhoneParticipantAsync(deliverer, 9, ct), DealErrors.PhoneParticipantNotFound);
await ExpectError(() => confirmations.ConfirmAsync(deliverer, phoneDeal.NegotiationId, new(revision + 2), ct),
    DealErrors.ParticipantUnavailable);
phoneDeal.ReceiverParticipantStatusCode = "Active";
DealConfirmationService.RequireActiveParticipants(phoneDeal);
Check(true, "Approval restriction lifts after the phone participant is confirmed");

// The proposer and already-agreed parties must validate revision before any idempotent success.
await ExpectError(() => confirmations.ConfirmAsync(requester, dealId, new(ExpectedRevisionId: revision - 1), ct), DealErrors.TermsRevisionOutdated);
await ExpectError(() => confirmations.ConfirmAsync(deliverer, dealId, new(ExpectedTermsRevision: 2), ct), DealErrors.TermsRevisionOutdated);
await ExpectError(() => confirmations.ConfirmAsync(requester, dealId, new(), ct), DealErrors.RevisionRequired);
await ExpectError(() => confirmations.ConfirmAsync(requester, dealId, new(revision, 2), ct), DealErrors.TermsRevisionOutdated);
await ExpectError(() => deals.UpdateTermsAsync(requester, dealId,
    new UpdateDealTermsRequest { ExpectedRevisionId = revision - 1, FinalPriceWithoutCommission = 100 }, ct), DealErrors.TermsRevisionOutdated);
await ExpectError(() => confirmations.ConfirmAsync(recipient, dealId, new(revision), ct), DealErrors.NotContractingParty);
Check((await confirmations.ConfirmAsync(requester, dealId, new(revision), ct)).AlreadyConfirmed == true,
    "Proposer's same revision is idempotent without accessing SQL");
Check((await confirmations.ConfirmAsync(requester, dealId, new(ExpectedTermsRevision: 3), ct)).AlreadyConfirmed == true,
    "Legacy revision number resolves only when current");
var confirmation = await confirmations.GetAsync(requester, dealId, ct);
Check(confirmation.DeliveryRequester.ConfirmedAtUtc == now && confirmation.AwaitingUserId == deliverer,
    "Proposal timestamp from current view");

deal.ReceiverParticipantStatusCode = "Pending";
deal.AreDeliveryParticipantsActive = false;
await db.SaveChangesAsync();
await ExpectError(() => confirmations.ConfirmAsync(deliverer, dealId, new(revision), ct), DealErrors.ParticipantUnavailable);
deal.ReceiverParticipantStatusCode = "Active";
deal.SenderParticipantStatusCode = "Rejected";
await db.SaveChangesAsync();
await ExpectError(() => confirmations.ConfirmAsync(deliverer, dealId, new(revision), ct), DealErrors.ParticipantUnavailable);
deal.SenderParticipantStatusCode = "Active";
deal.AreDeliveryParticipantsActive = true;
DealConfirmationService.RequireActiveParticipants(deal);
Check(DealErrors.FromSqlNumber(59971) == DealErrors.ParticipantUnavailable, "Assignment reuse is a safe client error");

// Actual immutable confirmation facts, no invented journal or separate requester confirmation.
deal.IsAgreed = true; deal.DelivererAccepted = true; deal.AgreedAtUtc = now.AddMinutes(1);
deal.DealExecutionStatusCode = "AwaitingPaymentMethodSelection";
await db.SaveChangesAsync();
await ExpectError(() => confirmations.ConfirmAsync(deliverer, dealId, new(revision - 1), ct), DealErrors.TermsRevisionOutdated);
Check((await confirmations.ConfirmAsync(deliverer, dealId, new(revision), ct)).AlreadyConfirmed == true,
    "Agreed revision is idempotent");
await ExpectError(() => confirmations.GetCodeAsync(recipient, dealId, ct), DealErrors.CodesNotAvailable);
await ExpectError(() => confirmations.GetCodeAsync(deliverer, dealId, ct), DealErrors.CodesNotAvailableToUser);
await ExpectError(() => stages.ChangeAsync(requester, dealId, "Handover", null, ct), DealErrors.DelivererOnly);
await ExpectError(() => stages.ChangeAsync(deliverer, dealId, "Problem", null, ct), DealErrors.InvalidStage);
await ExpectError(() => completions.ConfirmAsync(recipient, dealId, null, ct), DealErrors.DelivererOnly);
Check(DeliveryStageService.History(deal).Count == 0, "No physical confirmation before authorization");
deal.IsHandoverConfirmed = true; deal.HandoverConfirmedAtUtc = now.AddHours(1); deal.HandoverConfirmedByUserId = deliverer;
deal.IsDeliveryConfirmed = true; deal.DeliveryConfirmedAtUtc = now.AddHours(2); deal.DeliveryConfirmedByUserId = deliverer;
deal.DealExecutionStatusCode = "AwaitingPayout";
await db.SaveChangesAsync();
var history = DeliveryStageService.History(deal);
Check(history.Select(x => x.Stage).SequenceEqual(["Handover", "Delivery"]), "Two actual delivery facts in order");
var completion = await completions.ConfirmAsync(deliverer, dealId, null, ct);
Check(completion.IsCompleted && completion.DealStatus == "AwaitingPayout" && completion.WasRecorded == false,
    "Physical completion does not assert payout or write again");

// Database procedure error numbers, including concurrent stale revisions and payments.
foreach (var code in new[] { 52120, 52122, 51453 })
    Check(DealErrors.FromSqlNumber(code) == DealErrors.TermsRevisionOutdated, $"Stale SQL revision error {code}");
Check(DealErrors.FromSqlNumber(52123) == DealErrors.TermsUnchanged, "SQL unchanged terms");
Check(DealErrors.FromSqlNumber(52112) == DealErrors.FieldNotEditable, "SQL field authorization");
Check(DealErrors.FromSqlNumber(52205) == DealErrors.IncompleteTerms, "SQL incomplete terms");
Check(DealErrors.FromSqlNumber(52919) == DealErrors.RequesterNotParty, "SQL participant invariant");
foreach (var code in new[] { 52909, 52910, 52125, 52209, 52210 })
    Check(DealErrors.FromSqlNumber(code) == DealErrors.ParticipantUnavailable, $"Participant availability SQL error {code}");
Check(DealErrors.FromSqlNumber(52121) == DealErrors.DealNotDraft, "SQL rejects revision outside draft");
Check(DealErrors.FromSqlNumber(52906) == DealErrors.RequesterOnly, "SQL restricts participant selection to requester");
Check(DealErrors.FromSqlNumber(52304) == DealErrors.CodesNotAvailable && DealErrors.FromSqlNumber(52312) == DealErrors.CodesNotAvailable
    && DealErrors.FromSqlNumber(59966) == DealErrors.CodesNotAvailable,
    "SQL missing/changed secret");
Check(DealErrors.FromSqlNumber(52511) == DealErrors.AuthorizationCancellationRequired, "SQL cancellation payment state");
Check(DealErrors.FromSqlNumber(99999) is null, "Unrecognized SQL error is not disguised");

bool Valid(DealTermsRequest request) => Validator.TryValidateObject(request, new ValidationContext(request), [], true);
Check(!Valid(new CreateDealRequest { InteractionContextId = 1 }), "Empty proposal invalid");
Check(!Valid(new CreateDealRequest { InteractionContextId = 1, ReceivingLatitude = 48 }), "Incomplete coordinate pair invalid");
Check(!Valid(new CreateDealRequest { InteractionContextId = 1, FinalPriceWithoutCommission = 12.345m }), "Price scale rejected");
Check(!Valid(new CreateDealRequest { InteractionContextId = 1, FinalPriceWithoutCommission = 0 }), "Zero price rejected");
Check(Valid(new CreateDealRequest { InteractionContextId = 1, FinalPriceWithoutCommission = 1.23m }), "Partial proposal valid");
var previousCulture = CultureInfo.CurrentCulture;
CultureInfo.CurrentCulture = CultureInfo.GetCultureInfo("de-DE");
try
{
    using var json = JsonDocument.Parse(DealService.BuildChanges(new UpdateDealTermsRequest
    {
        ReceivingLatitude = 48.5, ReceivingLongitude = 35.25, FinalPriceWithoutCommission = 12.34m,
        SenderParticipantId = 5000000005L
    }));
    Check(json.RootElement.GetProperty("receivingCoordinates").GetString() == "POINT (35.25 48.5)",
        "SQL WKT uses longitude first and invariant culture");
    Check(json.RootElement.GetProperty("PriceWithoutCommission").GetDecimal() == 12.34m &&
        json.RootElement.GetProperty("Sender").GetInt64() == 5000000005L &&
        !json.RootElement.TryGetProperty("Receiver", out _), "SQL change codes, exact price and partial proposal");
}
finally { CultureInfo.CurrentCulture = previousCulture; }
foreach (var (sender, receiver) in new[] { (307L, 308L), (308L, 307L) })
{
    using var changes = JsonDocument.Parse(DealService.BuildChanges(new UpdateDealTermsRequest
    {
        SenderParticipantId = sender, ReceiverParticipantId = receiver
    }));
    Check(changes.RootElement.GetProperty("Sender").GetInt64() == sender &&
          changes.RootElement.GetProperty("Receiver").GetInt64() == receiver,
          "Both participant assignments are passed unchanged to the procedure");
}
await ExpectError(() => deals.UpdateTermsAsync(recipient, dealId,
    new UpdateDealTermsRequest { ExpectedRevisionId = revision, SenderParticipantId = 50, ReceiverParticipantId = 60 }, ct),
    DealErrors.NotContractingParty);
await ExpectError(() => deals.UpdateTermsAsync(100, dealId,
    new UpdateDealTermsRequest { ExpectedRevisionId = revision, SenderParticipantId = 50, ReceiverParticipantId = 60 }, ct),
    DealErrors.DealNotFound);
var protectedCode = codes.Protect(codes.Generate());
Check(codes.Matches(protectedCode, codes.Unprotect(protectedCode)), "Generated code can be verified");
Check(!codes.Matches(protectedCode, null), "Missing code cannot match");

// Verify actual SQL translation and view column names, without connecting to any server.
var capture = new DealSqlCapture();
var sqlOptions = new DbContextOptionsBuilder<AppDbContext>()
    .UseSqlServer("Server=unused.invalid;Database=DealTests;Integrated Security=true", o => o.UseNetTopologySuite())
    .AddInterceptors(new SuppressDealConnection(), capture).Options;
await using var sqlDb = new AppDbContext(sqlOptions);
try { await new DealService(sqlDb).GetAsync(deliverer, dealId, ct); }
catch (CapturedDealSqlException) { }
Check(capture.Sql is not null && capture.Sql.Contains("[dbo].[vCollaborativeDealDetails]") &&
      capture.Sql.Contains("[dbo].[vDealParticipantDetails]") && capture.Sql.Contains("[negotiationId]") &&
      capture.Sql.Contains("[latestRevisionId]") && capture.Sql.Contains("[authorDelivererUserId]"), "Actual view columns in translated query");
Check(!capture.Sql!.Contains("[collaborativeDealId]") && !capture.Sql.Contains("[validFrom]") &&
      !capture.Sql.Contains("confirmationTokenEncrypted"), "No removed temporal columns or secrets");
Check(capture.Parameters.Contains(dealId) && capture.Parameters.Contains(deliverer), "Read scoped by BIGINT IDs");
try { await new DealService(sqlDb).CreateAsync(requester,
    new CreateDealRequest { InteractionContextId = 12, FinalPriceWithoutCommission = 100 }, ct); }
catch (CapturedDealSqlException) { }
Check(capture.Sql!.Contains("dbo.vInteractionParticipant") && capture.Sql.Contains("participantStatusCode") &&
      capture.Parameters.Contains(requester) && capture.Parameters.Contains(12L), "Creation authorization before procedure");
try { await PaymentMethodsController.Query(sqlDb, requester).ToListAsync(ct); }
catch (CapturedDealSqlException) { }
Check(capture.Sql!.Contains("dbo.vUserPaymentMethodDetails") && capture.Sql.Contains("isActive = 1") &&
      capture.Sql.Contains("userId = @") && capture.Parameters.Contains(requester), "Payment methods filtered by JWT user and active state in SQL");
Check(!capture.Sql.Contains("recToken") && !capture.Sql.Contains("rec2Token"), "Payment method query excludes provider tokens");
Check(PaymentMethodsController.Mask("1234567890123456") == "**** 3456" &&
      PaymentMethodsController.Mask("invalid") == "****", "Card number output is safely masked");
await ExpectError(() => deals.SelectPaymentMethodAsync(recipient, dealId, 42, ct), DealErrors.NotContractingParty);
await ExpectError(() => deals.SelectPaymentMethodAsync(100, dealId, 42, ct), DealErrors.DealNotFound);
Check(DealErrors.FromSqlNumber(52408) == DealErrors.InvalidPaymentMethod &&
      DealErrors.FromSqlNumber(52310) == DealErrors.InvalidTransition, "Procedure errors map to safe payment and handover errors");
try { await DealPaymentStatusController.Query(sqlDb, dealId).ToListAsync(ct); }
catch (CapturedDealSqlException) { }
Check(capture.Sql!.Contains("dbo.vDealPaymentState") && capture.Sql.Contains("negotiationId = @") &&
      capture.Parameters.Contains(dealId), "Payment status is parameterized and scoped to the deal");
Check(capture.Sql.Contains("lastAttemptStatusCode") && capture.Sql.Contains("isPaymentOutcomeUncertain") &&
      capture.Sql.Contains("isSettlementSucceeded") && capture.Sql.Contains("isCourierPayoutSucceeded"),
      "Payment status includes failed or uncertain outcomes and both required operations");
Check(!capture.Sql.Contains("recToken") && !capture.Sql.Contains("wfpAuthCode") &&
      !capture.Sql.Contains("maskedCardNumber"), "Payment status excludes payment credentials");

// HTTP regression against the same seeded views, with the production account JWT events.
var key = new SymmetricSecurityKey(RandomNumberGenerator.GetBytes(32));
var builder = WebApplication.CreateBuilder(new WebApplicationOptions
{
    EnvironmentName = "Testing",
    ApplicationName = typeof(DealsController).Assembly.FullName
});
builder.Logging.ClearProviders();
builder.WebHost.UseUrls("http://127.0.0.1:0");
builder.Services.AddControllers().AddApplicationPart(typeof(DealsController).Assembly);
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(o => o.OperationFilter<PhoneInvitationOperationFilter>());
builder.Services.AddScoped<AppDbContext>(_ => new DealTestDbContext(options));
builder.Services.AddSingleton(codes);
builder.Services.AddScoped<DealService>();
builder.Services.AddScoped<SimPaymentService>();
builder.Services.AddScoped<DealConfirmationService>();
builder.Services.AddScoped<DeliveryStageService>();
builder.Services.AddScoped<DeliveryCompletionService>();
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
{
    o.MapInboundClaims = false;
    o.EventsType = typeof(AccountJwtBearerEvents);
    o.TokenValidationParameters = new TokenValidationParameters
    {
        ValidateIssuer = true, ValidIssuer = "deal-tests", ValidateAudience = true, ValidAudience = "deal-tests",
        ValidateIssuerSigningKey = true, IssuerSigningKey = key, ValidateLifetime = true
    };
});
builder.Services.AddRoleAuthorization();
builder.Services.AddSingleton<IRoleStore>(new DealTestRoleStore(requester));
await using var app = builder.Build();
app.UseSwagger();
app.UseAuthentication();
app.UseAuthorization();
app.MapControllers();
await app.StartAsync();
using var client = new HttpClient
{
    BaseAddress = new Uri(app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.Single())
};
void Authenticate(long userId)
{
    var token = new JwtSecurityTokenHandler().WriteToken(new JwtSecurityToken("deal-tests", "deal-tests",
        [new Claim("sub", userId.ToString(CultureInfo.InvariantCulture))], expires: DateTime.UtcNow.AddMinutes(5),
        signingCredentials: new SigningCredentials(key, SecurityAlgorithms.HmacSha256)));
    client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
}
async Task CheckHttp(HttpResponseMessage result, HttpStatusCode status, string? error = null)
{
    using (result)
    {
        Check(result.StatusCode == status, $"HTTP expected {status}; got {result.StatusCode}");
        if (error is not null)
        {
            using var json = JsonDocument.Parse(await result.Content.ReadAsStringAsync());
            Check(json.RootElement.GetProperty("code").GetString() == error, $"HTTP expected {error}");
        }
    }
}
var invitationPath = $"/api/deals/{dealId}/participants/60/invitation";
const string webhookPath = "/api/telegram/invitations";
using (var swagger = await client.GetFromJsonAsync<JsonDocument>("/swagger/v1/swagger.json"))
{
    var paths = swagger!.RootElement.GetProperty("paths");
    var invitation = paths.GetProperty("/api/deals/{dealId}/participants/{participantId}/invitation");
    Check(invitation.GetProperty("post").GetProperty("responses").TryGetProperty("429", out _) &&
        invitation.GetProperty("get").TryGetProperty("security", out _) && !paths.TryGetProperty(webhookPath, out _),
        "Swagger documents issuer, rate limit and status, hides webhook");
}
await CheckHttp(await client.GetAsync(invitationPath), HttpStatusCode.Unauthorized);
await CheckHttp(await client.PostAsync(invitationPath, null), HttpStatusCode.Unauthorized);
await CheckHttp(await client.PostAsJsonAsync(webhookPath, new { }), HttpStatusCode.NotFound);
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}"), HttpStatusCode.Unauthorized);
await CheckHttp(await client.GetAsync("/api/users/me/payment-methods"), HttpStatusCode.Unauthorized);
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}/payment"), HttpStatusCode.Unauthorized);
await CheckHttp(await client.PostAsync($"/api/deals/{dealId}/sim-payment/Authorization", null), HttpStatusCode.Unauthorized);
Authenticate(deliverer);
await CheckHttp(await client.GetAsync(invitationPath), HttpStatusCode.Forbidden);
await CheckHttp(await client.PostAsync(invitationPath, null), HttpStatusCode.Forbidden);
await CheckHttp(await client.PostAsJsonAsync("/api/deals/interactions/12/participants",
    new { participantSourceCode = "PhoneParticipant", phoneNumber = "invalid" }), HttpStatusCode.BadRequest);
await CheckHttp(await client.PostAsJsonAsync("/api/deals/interactions/12/participants",
    new { participantSourceCode = "PhoneParticipant" }), HttpStatusCode.BadRequest);
await CheckHttp(await client.PostAsync($"/api/deals/{dealId}/sim-payment/Authorization", null), HttpStatusCode.ServiceUnavailable, "sim_payment_disabled");
await CheckHttp(await client.PostAsJsonAsync($"/api/deals/{dealId}/confirmation", new { expectedRevisionId = revision - 1 }),
    HttpStatusCode.Conflict, "terms_revision_outdated");
await CheckHttp(await client.PutAsJsonAsync($"/api/deals/{dealId}/terms", new { expectedTermsRevision = 2, finalPriceWithoutCommission = 100 }),
    HttpStatusCode.Conflict, "terms_revision_outdated");
await CheckHttp(await client.PostAsJsonAsync($"/api/deals/{dealId}/confirmation", new { }),
    HttpStatusCode.BadRequest, "revision_required");
await CheckHttp(await client.PostAsJsonAsync("/api/deals", new { interactionContextId = 12, senderUserId = requester }),
    HttpStatusCode.BadRequest);
using (var result = await client.GetAsync($"/api/deals/{incomplete.NegotiationId}"))
{
    Check(result.StatusCode == HttpStatusCode.OK, "HTTP incomplete draft readable");
    using var json = JsonDocument.Parse(await result.Content.ReadAsStringAsync());
    Check(json.RootElement.GetProperty("terms").GetProperty("receivingLatitude").ValueKind == JsonValueKind.Null &&
        json.RootElement.GetProperty("latestRevisionId").GetInt64() == revision + 1, "HTTP preserves null and revision ID");
}
Authenticate(recipient);

await CheckHttp(await client.PutAsJsonAsync($"/api/deals/{dealId}/terms", new { expectedRevisionId = revision, senderParticipantId = 50, receiverParticipantId = 60 }),
    HttpStatusCode.Forbidden, "not_contracting_party");
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}/payment"), HttpStatusCode.Forbidden, "not_contracting_party");
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}/confirmation-codes"), HttpStatusCode.Conflict, "codes_not_available");
await CheckHttp(await client.PostAsJsonAsync($"/api/deals/{dealId}/completion", new { }), HttpStatusCode.Forbidden, "deliverer_only");
Authenticate(100);
await CheckHttp(await client.PutAsJsonAsync($"/api/deals/{dealId}/terms", new { expectedRevisionId = revision, senderParticipantId = 50, receiverParticipantId = 60 }),
    HttpStatusCode.NotFound, "deal_not_found");
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}/payment"), HttpStatusCode.NotFound, "deal_not_found");
await CheckHttp(await client.GetAsync($"/api/deals/{dealId}"), HttpStatusCode.NotFound, "deal_not_found");
Authenticate(requester);
await CheckHttp(await client.PostAsync(invitationPath, null), HttpStatusCode.ServiceUnavailable,
    "invitation_service_unavailable");
await CheckHttp(await client.GetAsync(invitationPath), HttpStatusCode.ServiceUnavailable,
    "invitation_service_unavailable");
await CheckHttp(await client.PostAsJsonAsync("/api/deals/interactions/12/participants",
    new { participantSourceCode = "phoneparticipant", phoneNumber = "+123" }),
    HttpStatusCode.ServiceUnavailable, "invitation_service_unavailable");
incomplete.SenderParticipantId = 70;
incomplete.SenderParticipantStatusCode = "Pending";
await db.SaveChangesAsync();
await CheckHttp(await client.PostAsJsonAsync($"/api/deals/{incomplete.NegotiationId}/confirmation",
    new { expectedRevisionId = revision + 1 }), HttpStatusCode.BadRequest, "participant_unavailable");
Check((await confirmations.GetAsync(requester, incomplete.NegotiationId, ct)).IsAgreed == false,
    "HTTP refusal did not agree the draft");
await app.StopAsync();
Console.WriteLine($"PASS: {checks} deal assertions");

sealed class DealTestDbContext(DbContextOptions<AppDbContext> options) : AppDbContext(options)
{
    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.Entity<CollaborativeDealDetails>().HasKey(x => x.NegotiationId);
        modelBuilder.Entity<DealParticipantDetails>().HasKey(x => new { x.NegotiationId, x.ParticipantId });
        modelBuilder.Entity<DealPhoneParticipantDetails>().HasKey(x => x.PhoneParticipantId);
    }
}
sealed class CapturedDealSqlException : Exception;
sealed class SuppressDealConnection : DbConnectionInterceptor
{
    public override ValueTask<InterceptionResult> ConnectionOpeningAsync(DbConnection connection,
        ConnectionEventData eventData, InterceptionResult result, CancellationToken cancellationToken = default) =>
        ValueTask.FromResult(InterceptionResult.Suppress());
}
sealed class DealSqlCapture : DbCommandInterceptor
{
    public string? Sql { get; private set; }
    public List<object> Parameters { get; } = [];
    public override ValueTask<InterceptionResult<DbDataReader>> ReaderExecutingAsync(DbCommand command,
        CommandEventData eventData, InterceptionResult<DbDataReader> result, CancellationToken cancellationToken = default)
    {
        Sql = command.CommandText;
        Parameters.AddRange(command.Parameters.Cast<DbParameter>().Select(p => p.Value!));
        throw new CapturedDealSqlException();
    }
}
sealed class DealTestRoleStore(long requesterId) : IRoleStore
{
    public Task<AccountRoles?> GetAccountRolesAsync(long userId, CancellationToken ct = default) =>
        Task.FromResult<AccountRoles?>(new AccountRoles(userId, false, userId == requesterId
            ? [new RoleRecord(AppRoles.DeliveryRequester, DateTime.UtcNow, false)] : []));
    public Task<bool> AddRoleAsync(long userId, string roleName, CancellationToken ct = default) =>
        throw new NotSupportedException();
}
