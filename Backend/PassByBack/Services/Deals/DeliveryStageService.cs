using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

/// <summary>Етапи посилки погодженої угоди (dbo.DeliveryStage).</summary>
public static class DeliveryStages
{
    public const string PickedUp = "PickedUp";
    public const string InProgress = "InProgress";
    public const string Delivered = "Delivered";
    public const string Problem = "Problem";

    public static readonly IReadOnlyList<string> All = [PickedUp, InProgress, Delivered, Problem];

    public static bool TryNormalize(string? input, out string stage)
    {
        stage = All.FirstOrDefault(x => string.Equals(x, input?.Trim(), StringComparison.OrdinalIgnoreCase)) ?? "";
        return stage.Length > 0;
    }
}

/// <summary>
/// Збереження етапів доставки та історії їх змін.
///
/// Журнал dbo.DealDeliveryStageChange змінює лише процедура ChangeDealDeliveryStage:
/// вона перевіряє учасника, стан угоди та допустимий перехід і записує час,
/// виконавця й причину проблеми. Поточний етап — останній запис журналу.
/// Backend додатково перевіряє код передачі посилки для етапу PickedUp.
/// </summary>
public sealed class DeliveryStageService(
    AppDbContext db,
    DealService deals,
    DealConfirmationService confirmations,
    DealConfirmationCodes codes)
{
    public async Task<IReadOnlyList<DealDeliveryStageHistory>> GetHistoryAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        _ = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        return await DealService.ReadAsync(() => db.DealDeliveryStageHistory.AsNoTracking()
            .Where(x => x.CollaborativeDealId == dealId)
            .OrderBy(x => x.StageSequence)
            .ToListAsync(cancellationToken));
    }

    /// <summary>Поточний етап або null, якщо посилку ще не передано кур'єру.</summary>
    public async Task<(CollaborativeDealDetails Deal, DealDeliveryStageHistory? Current)> GetCurrentAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        var current = await DealService.ReadAsync(() => db.DealDeliveryStageHistory.AsNoTracking()
            .Where(x => x.CollaborativeDealId == dealId && x.IsCurrent)
            .SingleOrDefaultAsync(cancellationToken));

        return (deal, current);
    }

    /// <summary>
    /// Перехід на новий етап. Для PickedUp кур'єр передає код, який йому показує відправник.
    /// </summary>
    public async Task<DealDeliveryStageHistory> ChangeAsync(
        long userId, long dealId, string stageCode, string? problemReason, string? pickupCode,
        CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        if (!DeliveryStages.TryNormalize(stageCode, out var stage))
        {
            throw new DealException(DealErrors.InvalidStage);
        }

        if (stage == DeliveryStages.PickedUp &&
            deal.DelivererUserId == userId &&
            deal.DealExecutionStatusCode == "AwaitingHandover")
        {
            var stored = await confirmations.GetStoredCodesAsync(dealId, cancellationToken);
            if (!codes.Matches(stored.Pickup, pickupCode))
            {
                throw new DealException(DealErrors.InvalidPickupCode);
            }
        }

        var changeId = await DealService.RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.ChangeDealDeliveryStage",
            [
                BigIntParameter("@CollaborativeDealId", dealId),
                BigIntParameter("@ActorUserId", userId),
                VarCharParameter("@NewStageCode", stage, 64),
                NVarCharParameter("@ProblemReason", problemReason, 1000)
            ],
            reader => reader.GetInt64(reader.GetOrdinal("dealDeliveryStageChangeId")),
            cancellationToken));

        return await DealService.ReadAsync(() => db.DealDeliveryStageHistory.AsNoTracking()
            .SingleAsync(x => x.DealDeliveryStageChangeId == changeId, cancellationToken));
    }
}
