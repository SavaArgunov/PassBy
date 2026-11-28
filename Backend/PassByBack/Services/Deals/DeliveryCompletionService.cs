using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

/// <summary>Результат виклику ConfirmDealDeliveryCompletion.</summary>
public sealed record CompletionConfirmationResult(
    DealDeliveryCompletion Completion,
    string Party,
    bool WasRecorded);

/// <summary>
/// Збереження підсумкового результату доставки.
///
/// Підтвердження сторін зберігає dbo.DealCompletionConfirmation (хто й коли).
/// Коли підтвердили обидві сторони, ConfirmDealDeliveryCompletion атомарно
/// додає фінальний етап Delivered і переводить угоду InTransit → AwaitingPayout.
/// Підсумок читається з dbo.vDealDeliveryCompletion, окремо не дублюється.
/// </summary>
public sealed class DeliveryCompletionService(
    AppDbContext db,
    DealService deals,
    DealConfirmationService confirmations,
    DealConfirmationCodes codes)
{
    public async Task<DealDeliveryCompletion> GetAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        _ = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        return await ReadAsync(dealId, cancellationToken);
    }

    /// <summary>
    /// Підтвердження вручення стороною угоди. Кур'єр передає код доставки,
    /// який йому показує отримувач. Повторне підтвердження нічого не змінює.
    /// </summary>
    public async Task<CompletionConfirmationResult> ConfirmAsync(
        long userId, long dealId, string? deliveryCode, CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        if (deal.DelivererUserId == userId)
        {
            var current = await ReadAsync(dealId, cancellationToken);
            var alreadyConfirmed = current.IsCompleted || current.DelivererConfirmedAtUtc is not null;

            if (!alreadyConfirmed && deal.DealExecutionStatusCode == "InTransit")
            {
                var stored = await confirmations.GetStoredCodesAsync(dealId, cancellationToken);
                if (!codes.Matches(stored.Delivery, deliveryCode))
                {
                    throw new DealException(DealErrors.InvalidDeliveryCode);
                }
            }
        }

        var (party, wasRecorded) = await DealService.RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.ConfirmDealDeliveryCompletion",
            [
                BigIntParameter("@CollaborativeDealId", dealId),
                BigIntParameter("@ActorUserId", userId)
            ],
            reader => (
                reader.GetString(reader.GetOrdinal("partyCode")),
                reader.GetBoolean(reader.GetOrdinal("wasRecorded"))),
            cancellationToken));

        return new CompletionConfirmationResult(await ReadAsync(dealId, cancellationToken), party, wasRecorded);
    }

    private Task<DealDeliveryCompletion> ReadAsync(long dealId, CancellationToken cancellationToken) =>
        DealService.ReadAsync(() => db.DealDeliveryCompletion.AsNoTracking()
            .SingleAsync(x => x.CollaborativeDealId == dealId, cancellationToken));
}
