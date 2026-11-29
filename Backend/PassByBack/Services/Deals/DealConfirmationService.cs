using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

/// <summary>
/// Взаємне підтвердження угоди.
///
/// Модель погодження задана в БД: автор редакції (lastProposedByUserId)
/// погоджується з нею, коли її пропонує; угода укладається, коли поточну
/// редакцію погоджує інша сторона (AcceptCollaborativeDeal: Draft → AwaitingHandover).
/// Окремої таблиці підтверджень немає: обидва факти випливають з історії угоди.
/// </summary>
public sealed class DealConfirmationService(
    AppDbContext db,
    DealService deals,
    DealConfirmationCodes codes)
{
    public async Task<DealConfirmationResponse> GetAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        return await ToResponseAsync(deal, alreadyConfirmed: null, cancellationToken);
    }

    /// <summary>
    /// Підтвердження поточної редакції стороною угоди.
    /// Повторне підтвердження нічого не змінює й повертає поточний стан
    /// з alreadyConfirmed = true.
    /// </summary>
    public async Task<DealConfirmationResponse> ConfirmAsync(
        long userId, long dealId, ConfirmDealRequest request, CancellationToken cancellationToken)
    {
        var deal = await deals.FindContractingAsync(userId, dealId, cancellationToken);

        if (deal.DealExecutionStatusCode == "Failed")
        {
            throw new DealException(DealErrors.DealFinalized);
        }

        if (HasConfirmed(deal, userId))
        {
            return await ToResponseAsync(deal, alreadyConfirmed: true, cancellationToken);
        }

        if (request.ExpectedTermsRevision != deal.TermsRevision)
        {
            throw new DealException(DealErrors.TermsRevisionOutdated);
        }

        var pickupCode = codes.Generate();
        string deliveryCode;
        do
        {
            deliveryCode = codes.Generate();
        }
        while (deliveryCode == pickupCode);

        try
        {
            await DealService.RunAsync(() => db.ExecuteProcedureAsync(
                "dbo.AcceptCollaborativeDeal",
                [
                    BigIntParameter("@CollaborativeDealId", dealId),
                    BigIntParameter("@ActorUserId", userId),
                    BigIntParameter("@ExpectedTermsRevision", request.ExpectedTermsRevision),
                    VarBinaryParameter("@PickupConfirmationTokenEncrypted", codes.Protect(pickupCode)),
                    VarBinaryParameter("@DeliveryConfirmationTokenEncrypted", codes.Protect(deliveryCode))
                ],
                reader => reader.GetString(reader.GetOrdinal("dealExecutionStatusCode")),
                cancellationToken));
        }
        catch (DealException ex) when (ex.Error == DealErrors.DealNotDraft || ex.Error == DealErrors.AlreadyConfirmed)
        {
            // Паралельний запит уже погодив угоду або користувач щойно став автором редакції.
            var current = await deals.FindContractingAsync(userId, dealId, cancellationToken);
            if (HasConfirmed(current, userId))
            {
                return await ToResponseAsync(current, alreadyConfirmed: true, cancellationToken);
            }

            throw;
        }

        var updated = await deals.FindContractingAsync(userId, dealId, cancellationToken);
        return await ToResponseAsync(updated, alreadyConfirmed: false, cancellationToken);
    }

    /// <summary>
    /// Коди підтвердження: відправник отримує код передачі, отримувач — код доставки.
    /// Кур'єр (якщо він не відправник/отримувач, що заборонено тригером) кодів не бачить.
    /// </summary>
    public async Task<DealConfirmationCodesResponse> GetCodesAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        var isSender = deal.SenderUserId == userId;
        var isReceiver = deal.ReceiverUserId == userId;

        if (!isSender && !isReceiver)
        {
            throw new DealException(DealErrors.CodesNotAvailableToUser);
        }

        if (!deal.IsAgreed || !deal.IsActive)
        {
            throw new DealException(DealErrors.CodesNotAvailable);
        }

        var tokens = await GetStoredCodesAsync(dealId, cancellationToken);

        return new DealConfirmationCodesResponse(
            dealId,
            isSender && deal.DealExecutionStatusCode == "AwaitingHandover" && tokens.Pickup is not null
                ? codes.Unprotect(tokens.Pickup)
                : null,
            isReceiver && tokens.Delivery is not null
                ? codes.Unprotect(tokens.Delivery)
                : null);
    }

    internal async Task<StoredDealCodes> GetStoredCodesAsync(long dealId, CancellationToken cancellationToken)
    {
        var rows = await DealService.ReadAsync(() => db.Database
            .SqlQuery<StoredDealCodes>($"""
                SELECT pickupConfirmationTokenEncrypted AS Pickup,
                       deliveryConfirmationTokenEncrypted AS Delivery
                FROM dbo.CollaborativeDeal
                WHERE collaborativeDealId = {dealId}
                """)
            .ToListAsync(cancellationToken));

        return rows.Count == 1 ? rows[0] : throw new DealException(DealErrors.DealNotFound);
    }

    private static bool HasConfirmed(CollaborativeDealDetails deal, long userId) =>
        deal.IsAgreed ||
        (deal.DealExecutionStatusCode == "Draft" && deal.LastProposedByUserId == userId);

    private async Task<DealConfirmationResponse> ToResponseAsync(
        CollaborativeDealDetails deal, bool? alreadyConfirmed, CancellationToken cancellationToken)
    {
        // Автор редакції погодився з нею в момент, коли її запропонував:
        // для чернетки це початок поточної версії рядка, інакше — початок
        // останньої Draft-версії в історії.
        var proposedAtUtc = deal.DealExecutionStatusCode == "Draft"
            ? deal.ValidFrom
            : await GetLastDraftStartAsync(deal.CollaborativeDealId, cancellationToken);

        PartyConfirmation Party(long partyUserId, bool accepted) => new(
            partyUserId,
            accepted,
            !accepted ? null
                : partyUserId == deal.LastProposedByUserId ? proposedAtUtc
                : deal.AgreedAtUtc);

        var deliverer = Party(deal.DelivererUserId, deal.DelivererAccepted);
        var requester = Party(deal.DeliveryRequesterUserId, deal.DeliveryRequesterAccepted);

        var status = deal.IsAgreed ? DealConfirmationStatuses.Agreed
            : deal.DealExecutionStatusCode == "Failed" ? DealConfirmationStatuses.Cancelled
            : !deliverer.Confirmed ? DealConfirmationStatuses.AwaitingDeliverer
            : DealConfirmationStatuses.AwaitingDeliveryRequester;

        long? awaitingUserId = status switch
        {
            DealConfirmationStatuses.AwaitingDeliverer => deal.DelivererUserId,
            DealConfirmationStatuses.AwaitingDeliveryRequester => deal.DeliveryRequesterUserId,
            _ => null
        };

        return new DealConfirmationResponse(
            deal.CollaborativeDealId,
            status,
            deal.DealExecutionStatusCode,
            deal.TermsRevision,
            deal.IsAgreed,
            deal.AgreedAtUtc,
            deliverer,
            requester,
            awaitingUserId,
            alreadyConfirmed);
    }

    private async Task<DateTime?> GetLastDraftStartAsync(long dealId, CancellationToken cancellationToken)
    {
        var value = await DealService.ReadAsync(() => db.Database
            .SqlQuery<DateTime?>($"""
                SELECT MAX(validFrom) AS [Value]
                FROM dbo.CollaborativeDealHistory
                WHERE collaborativeDealId = {dealId}
                  AND dealExecutionStatusCode = 'Draft'
                """)
            .SingleAsync(cancellationToken));

        return value is null ? null : DateTime.SpecifyKind(value.Value, DateTimeKind.Utc);
    }
}

public sealed record StoredDealCodes(byte[]? Pickup, byte[]? Delivery);
