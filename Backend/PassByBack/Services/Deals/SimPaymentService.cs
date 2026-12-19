using System.Data;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Controllers;
using PassByBack.Data;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

public sealed class SimPaymentService(AppDbContext db, DealService deals, IConfiguration config, IHostEnvironment environment)
{
    private static readonly DealError Disabled = new(503, "sim_payment_disabled", "SIM-оплата недоступна.");
    private static readonly DealError Conflict = new(409, "sim_payment_conflict", "SIM-операція недоступна. Оновіть стан оплати.");

    public async Task<SimPaymentResponse> ExecuteAsync(long userId, long dealId, string operation, CancellationToken ct)
    {
        var (merchantId, succeeds) = Settings();
        if (operation is not ("Authorization" or "Settlement" or "CourierPayout"))
            throw new DealException(new DealError(400, "invalid_sim_operation", "Невідомий етап SIM-оплати."));
        var deal = await deals.FindContractingAsync(userId, dealId, ct);
        if ((operation == "CourierPayout" ? deal.AuthorDelivererUserId : deal.AuthorDeliveryRequesterUserId) != userId)
            throw new DealException(operation == "CourierPayout" ? DealErrors.DelivererOnly :
                new DealError(403, "requester_only", "Цю SIM-операцію виконує замовник."));

        await using var tx = await db.Database.BeginTransactionAsync(ct);
        try
        {
            // Зовнішня транзакція утримує блокування підготовки до запису результату.
            var plan = await db.ExecuteProcedureAsync("dbo.GetNextDealPaymentOperation",
                [BigIntParameter("@NegotiationId", dealId), BigIntParameter("@MerchantAccountId", merchantId),
                    new SqlParameter("@CancelAuthorization", SqlDbType.Bit) { Value = false }],
                r => new SimPlan(r.GetString(r.GetOrdinal("operationCode")), r.GetDecimal(r.GetOrdinal("requestedAmount")),
                    r.GetString(r.GetOrdinal("currency")), r.GetString(r.GetOrdinal("orderReference")),
                    r.IsDBNull(r.GetOrdinal("requesterPaymentMethodId")) ? null : r.GetInt64(r.GetOrdinal("requesterPaymentMethodId")),
                    r.IsDBNull(r.GetOrdinal("delivererPaymentMethodId")) ? null : r.GetInt64(r.GetOrdinal("delivererPaymentMethodId"))), ct);
            if (plan.Operation != operation || plan.RequesterMethodId is null || plan.DelivererMethodId is null)
                throw new DealException(Conflict);

            var eligible = await db.Database.SqlQuery<int>($"""
                SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.MerchantAccount WHERE merchantAccountId = {merchantId} AND providerCode = 'SIM')
                    AND EXISTS (SELECT 1 FROM dbo.vDealSelectedPaymentMethod WHERE negotiationId = {dealId}
                        AND interactionParticipantRoleCode = 'DeliveryRequester' AND userId = {deal.AuthorDeliveryRequesterUserId}
                        AND paymentMethodId = {plan.RequesterMethodId} AND cardType = 'SIM' AND isPaymentActive = 1)
                    AND EXISTS (SELECT 1 FROM dbo.vDealSelectedPaymentMethod WHERE negotiationId = {dealId}
                        AND interactionParticipantRoleCode = 'Deliverer' AND userId = {deal.AuthorDelivererUserId}
                        AND paymentMethodId = {plan.DelivererMethodId} AND cardType = 'SIM' AND isPaymentActive = 1)
                    AND NOT EXISTS (SELECT 1 FROM dbo.WFPOperationAttempt a
                        JOIN dbo.MerchantAccount m ON m.merchantAccountId = a.merchantAccountId
                        WHERE a.negotiationId = {dealId} AND (m.providerCode <> 'SIM' OR a.merchantAccountId <> {merchantId}))
                    THEN 1 ELSE 0 END AS [Value]
                """).SingleAsync(ct);
            if (eligible != 1) throw new DealException(Conflict);

            var (operationType, positiveStatus) = operation switch
            {
                "Authorization" => ("AUTH", "WAITINGAUTHCOMPLETE"),
                "Settlement" => ("SETTLE", "APPROVED"),
                _ => ("P2P_CREDIT", "APPROVED")
            };
            var result = succeeds ? "Succeeded" : "ProviderRejected";
            await db.ExecuteProcedureAsync("dbo.CreatePaymentOperationAttempt",
                [BigIntParameter("@NegotiationId", dealId), VarCharParameter("@OperationCode", operation, 64),
                    BigIntParameter("@MerchantAccountId", merchantId), VarCharParameter("@WfpOperationType", operationType, 64),
                    DecimalParameter("@RequestedAmount", plan.Amount, 18, 2), VarCharParameter("@Currency", plan.Currency, 3),
                    NVarCharParameter("@OrderReference", plan.OrderReference, 100), VarCharParameter("@AttemptStatusCode", result, 64),
                    DecimalParameter("@ConfirmedAmount", succeeds ? plan.Amount : 0m, 18, 2),
                    VarCharParameter("@WfpTransactionStatus", succeeds ? positiveStatus : "DECLINED", 64),
                    new SqlParameter("@WfpReasonCode", SqlDbType.Int) { Value = succeeds ? 1100 : 0 },
                    new SqlParameter("@ResponseReceivedAtUtc", SqlDbType.DateTime2) { Value = DateTime.UtcNow }],
                r => r.GetInt64(r.GetOrdinal("attemptId")), ct);

            var state = await DealPaymentStatusController.Query(db, dealId).SingleAsync(ct);
            var recordedSuccess = operation switch
            {
                "Authorization" => state.IsAuthorizationSucceeded,
                "Settlement" => state.IsSettlementSucceeded,
                _ => state.IsCourierPayoutSucceeded
            };
            if (state.HasPaymentInconsistency != false || state.IsPaymentOutcomeUncertain != false ||
                state.LastOperationCode != operation || state.LastAttemptStatusCode != result || recordedSuccess != succeeds)
                throw new DealException(Conflict);
            await tx.CommitAsync(ct);
            return new SimPaymentResponse(dealId, operation, result, true);
        }
        catch (SqlException ex) when (ex.Number is >= 52409 and <= 52427 or 51102 or 51103 or 51104 or 1205)
        {
            throw new DealException(Conflict);
        }
    }

    private (long MerchantId, bool Succeeds) Settings()
    {
        if (!environment.IsDevelopment() || !config.GetValue<bool>("SimPayments:Enabled") ||
            !string.IsNullOrEmpty(config["VERCEL_ENV"])) throw new DealException(Disabled);
        var expectedServer = config["SimPayments:Server"];
        var expectedDatabase = config["SimPayments:Database"];
        var connectionString = config.GetConnectionString("DefaultConnection");
        if (string.IsNullOrWhiteSpace(expectedServer) || string.IsNullOrWhiteSpace(expectedDatabase) ||
            string.IsNullOrWhiteSpace(connectionString)) throw new DealException(Disabled);
        var connection = new SqlConnectionStringBuilder(connectionString);
        if (!string.Equals(connection.DataSource.Trim(), expectedServer.Trim(), StringComparison.OrdinalIgnoreCase) ||
            !string.Equals(connection.InitialCatalog, expectedDatabase.Trim(), StringComparison.OrdinalIgnoreCase) ||
            !long.TryParse(config["SimPayments:MerchantAccountId"], out var merchantId) || merchantId <= 0)
            throw new DealException(Disabled);
        return config["SimPayments:Result"] switch
        {
            "Succeeded" => (merchantId, true),
            "ProviderRejected" => (merchantId, false),
            _ => throw new DealException(Disabled)
        };
    }

    private sealed record SimPlan(string Operation, decimal Amount, string Currency, string OrderReference,
        long? RequesterMethodId, long? DelivererMethodId);
}

public sealed record SimPaymentResponse(long DealId, string Operation, string Result, bool IsSimulation);
