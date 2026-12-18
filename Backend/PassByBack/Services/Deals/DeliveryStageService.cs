using System.Security.Cryptography;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

public sealed class DeliveryStageService(AppDbContext db, DealService deals, DealConfirmationCodes codes)
{
    public const string Handover = "Handover";
    public const string Delivery = "Delivery";

    public async Task<CollaborativeDealDetails> GetAsync(long userId, long dealId, CancellationToken cancellationToken) =>
        await deals.FindVisibleAsync(userId, dealId, cancellationToken) ?? throw new DealException(DealErrors.DealNotFound);

    public static IReadOnlyList<DeliveryStageChangeResponse> History(CollaborativeDealDetails deal)
    {
        var history = new List<DeliveryStageChangeResponse>(2);
        if (deal.IsHandoverConfirmed && deal.HandoverConfirmedAtUtc is DateTime handover &&
            deal.HandoverConfirmedByUserId is long handoverBy)
            history.Add(new(1, null, Handover, handover, handoverBy));
        if (deal.IsDeliveryConfirmed && deal.DeliveryConfirmedAtUtc is DateTime delivery &&
            deal.DeliveryConfirmedByUserId is long deliveryBy)
            history.Add(new(2, deal.IsHandoverConfirmed ? Handover : null, Delivery, delivery, deliveryBy));
        return history;
    }

    public async Task<DeliveryStageChangeResponse> ChangeAsync(long userId, long dealId, string stageCode,
        string? pickupCode, CancellationToken cancellationToken)
    {
        if (!string.Equals(stageCode, Handover, StringComparison.OrdinalIgnoreCase))
            throw new DealException(DealErrors.InvalidStage);
        var (deal, _) = await ConfirmAsync(userId, dealId, Handover, pickupCode, cancellationToken);
        return History(deal).Single(x => x.Stage == Handover);
    }

    internal async Task<(CollaborativeDealDetails Deal, bool WasRecorded)> ConfirmAsync(long userId, long dealId,
        string stage, string? suppliedCode, CancellationToken cancellationToken)
    {
        var deal = await GetAsync(userId, dealId, cancellationToken);
        if (deal.AuthorDelivererUserId != userId)
            throw new DealException(DealErrors.DelivererOnly);

        if (stage == Handover ? deal.IsHandoverConfirmed : deal.IsDeliveryConfirmed)
            return (deal, false);

        // Процедура одночасно перевіряє особу кур'єра, стан угоди та доступність секрету.
        var encrypted = await DealService.RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.GetDealDeliverySecretForVerification",
            [BigIntParameter("@NegotiationId", dealId), BigIntParameter("@ActorUserId", userId),
                VarCharParameter("@StageCode", stage, 16)],
            reader => reader.GetFieldValue<byte[]>(reader.GetOrdinal("confirmationTokenEncrypted")), cancellationToken));

        bool matches;
        try
        {
            matches = codes.Matches(encrypted, suppliedCode);
        }
        catch (CryptographicException)
        {
            throw new DealException(DealErrors.CodesNotAvailable);
        }
        if (!matches)
            throw new DealException(stage == Handover ? DealErrors.InvalidPickupCode : DealErrors.InvalidDeliveryCode);

        // Передаємо саме перевірений шифротекст. Нове шифрування створило б інший nonce.
        await DealService.RunAsync(() => db.ExecuteProcedureAsync(
            stage == Handover ? "dbo.ConfirmDealHandover" : "dbo.ConfirmDealDelivery",
            [BigIntParameter("@NegotiationId", dealId), BigIntParameter("@ActorUserId", userId),
                VarBinaryParameter("@VerifiedTokenEncrypted", encrypted)],
            reader => reader.GetString(reader.GetOrdinal("dealExecutionStatusCode")), cancellationToken));

        return (await GetAsync(userId, dealId, cancellationToken), true);
    }
}
