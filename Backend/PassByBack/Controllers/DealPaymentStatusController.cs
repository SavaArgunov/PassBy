using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Services.Deals;

namespace PassByBack.Controllers;

[ApiController]
[Authorize]
[Route("api/deals/{dealId:long:min(1)}/payment")]
[TypeFilter(typeof(DealExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class DealPaymentStatusController(AppDbContext db, DealService deals) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<DealPaymentStatusResponse>> Get(long dealId, CancellationToken cancellationToken)
    {
        var userId = long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);
        _ = await deals.FindContractingAsync(userId, dealId, cancellationToken);
        var state = await Query(db, dealId).SingleOrDefaultAsync(cancellationToken);
        if (state is null)
            return Conflict(new { code = "payment_state_unavailable", message = "Платіжний стан для цієї угоди недоступний." });

        return Ok(new DealPaymentStatusResponse(state.NegotiationId, state.Currency,
            state.FinalPriceWithoutCommission, state.RelevantCommissionRate, state.CommissionAmount,
            state.FinalPriceWithCommission, state.IsAuthorizationSucceeded, state.IsSettlementSucceeded,
            state.IsCourierPayoutSucceeded, state.IsAuthorizationCancellationSucceeded, state.IsPaymentRefundSucceeded,
            state.IsPaymentOutcomeUncertain, state.HasPaymentInconsistency, state.NextPaymentOperationCode,
            state.LastOperationCode, state.LastAttemptStatusCode, AsUtc(state.LastAttemptAtUtc)));
    }

    private static DateTime? AsUtc(DateTime? value) => value.HasValue
        ? DateTime.SpecifyKind(value.Value, DateTimeKind.Utc) : null;

    internal static IQueryable<DealPaymentStatusRow> Query(AppDbContext db, long dealId) =>
        db.Database.SqlQuery<DealPaymentStatusRow>($"""
            SELECT negotiationId, currency, finalPriceWithoutCommission, relevantCommissionRate,
                   commissionAmount, finalPriceWithCommission, isAuthorizationSucceeded, isSettlementSucceeded,
                   isCourierPayoutSucceeded, isAuthorizationCancellationSucceeded, isPaymentRefundSucceeded,
                   isPaymentOutcomeUncertain, hasPaymentInconsistency, nextPaymentOperationCode,
                   lastOperationCode, lastAttemptStatusCode, lastAttemptAtUtc
            FROM dbo.vDealPaymentState WHERE negotiationId = {dealId}
            """);
}

public sealed class DealPaymentStatusRow
{
    public long NegotiationId { get; set; }
    public string Currency { get; set; } = string.Empty;
    public decimal FinalPriceWithoutCommission { get; set; }
    public decimal? RelevantCommissionRate { get; set; }
    public decimal? CommissionAmount { get; set; }
    public decimal? FinalPriceWithCommission { get; set; }
    public bool? IsAuthorizationSucceeded { get; set; }
    public bool? IsSettlementSucceeded { get; set; }
    public bool? IsCourierPayoutSucceeded { get; set; }
    public bool? IsAuthorizationCancellationSucceeded { get; set; }
    public bool? IsPaymentRefundSucceeded { get; set; }
    public bool? IsPaymentOutcomeUncertain { get; set; }
    public bool? HasPaymentInconsistency { get; set; }
    public string? NextPaymentOperationCode { get; set; }
    public string? LastOperationCode { get; set; }
    public string? LastAttemptStatusCode { get; set; }
    public DateTime? LastAttemptAtUtc { get; set; }
}

public sealed record DealPaymentStatusResponse(
    long DealId, string Currency, decimal FinalPriceWithoutCommission, decimal? RelevantCommissionRate,
    decimal? CommissionAmount, decimal? FinalPriceWithCommission, bool? IsAuthorizationSucceeded,
    bool? IsSettlementSucceeded, bool? IsCourierPayoutSucceeded, bool? IsAuthorizationCancellationSucceeded,
    bool? IsPaymentRefundSucceeded, bool? IsPaymentOutcomeUncertain, bool? HasPaymentInconsistency,
    string? NextPaymentOperationCode, string? LastOperationCode, string? LastAttemptStatusCode,
    DateTime? LastAttemptAtUtc);
