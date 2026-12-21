using System.Security.Cryptography;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

public sealed class DealConfirmationService(AppDbContext db, DealService deals, DealConfirmationCodes codes)
{
    public async Task<DealConfirmationResponse> GetAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);
        return ToResponse(deal, null);
    }

    public async Task<DealConfirmationResponse> ConfirmAsync(long userId, long dealId, ConfirmDealRequest request,
        CancellationToken cancellationToken)
    {
        var deal = await deals.FindContractingAsync(userId, dealId, cancellationToken);
        var revisionId = DealService.RequireRevision(deal, request.ExpectedRevisionId, request.ExpectedTermsRevision);
        if (deal.DealExecutionStatusCode == "Failed")
            throw new DealException(DealErrors.DealFinalized);
        if (HasConfirmed(deal, userId))
            return ToResponse(deal, true);

        RequireParticipantsConfirmed(deal);

        var pickupCode = codes.Generate();
        string deliveryCode;
        do { deliveryCode = codes.Generate(); } while (deliveryCode == pickupCode);

        try
        {
            await DealService.RunAsync(() => db.ExecuteProcedureAsync(
                "dbo.AcceptCollaborativeDeal",
                [
                    BigIntParameter("@NegotiationId", dealId),
                    BigIntParameter("@ActorUserId", userId),
                    BigIntParameter("@ExpectedRevisionId", revisionId),
                    VarBinaryParameter("@PickupConfirmationTokenEncrypted", codes.Protect(pickupCode)),
                    VarBinaryParameter("@DeliveryConfirmationTokenEncrypted", codes.Protect(deliveryCode))
                ],
                reader => reader.GetInt64(reader.GetOrdinal("negotiationId")), cancellationToken));
        }
        catch (DealException ex) when (ex.Error == DealErrors.DealNotDraft || ex.Error == DealErrors.AlreadyConfirmed)
        {
            var current = await deals.FindContractingAsync(userId, dealId, cancellationToken);
            // Ідемпотентність лише для тієї редакції, яку користувач дійсно бачив.
            DealService.RequireRevision(current, revisionId, request.ExpectedTermsRevision);
            if (current.DealExecutionStatusCode != "Failed" && HasConfirmed(current, userId))
                return ToResponse(current, true);
            throw;
        }

        var updated = await deals.FindContractingAsync(userId, dealId, cancellationToken);
        return ToResponse(updated, false);
    }

    /// <summary>
    /// Остаточне погодження неможливе, поки призначений відправник або отримувач (зокрема запрошений за телефоном)
    /// очікує підтвердження участі. Остаточну перевірку виконує також AcceptCollaborativeDeal.
    /// </summary>
    internal static void RequireParticipantsConfirmed(CollaborativeDealDetails deal)
    {
        if (deal.SenderParticipantId is not null && deal.SenderParticipantStatusCode == "Pending" ||
            deal.ReceiverParticipantId is not null && deal.ReceiverParticipantStatusCode == "Pending")
            throw new DealException(DealErrors.ParticipantNotConfirmed);
    }

    internal static bool HasConfirmed(CollaborativeDealDetails deal, long userId) =>
        deal.DealExecutionStatusCode is not null &&
        (deal.AuthorDelivererUserId == userId && deal.DelivererAccepted ||
         deal.AuthorDeliveryRequesterUserId == userId && deal.DeliveryRequesterAccepted);

    internal static DealConfirmationResponse ToResponse(CollaborativeDealDetails deal, bool? alreadyConfirmed)
    {
        PartyConfirmation Party(long userId, bool accepted) => new(userId, accepted,
            !accepted ? null : userId == deal.LastProposedByUserId ? deal.LastProposedAtUtc : deal.AgreedAtUtc);

        var deliverer = Party(deal.AuthorDelivererUserId, deal.DelivererAccepted);
        var requester = Party(deal.AuthorDeliveryRequesterUserId, deal.DeliveryRequesterAccepted);
        var status = deal.DealExecutionStatusCode switch
        {
            null => null,
            "Failed" => DealConfirmationStatuses.Cancelled,
            _ when deal.IsAgreed => DealConfirmationStatuses.Agreed,
            "Draft" when deal.LatestRevisionId is null => null,
            "Draft" when !deliverer.Confirmed => DealConfirmationStatuses.AwaitingDeliverer,
            "Draft" => DealConfirmationStatuses.AwaitingDeliveryRequester,
            _ => null
        };
        long? awaitingUserId = status switch
        {
            DealConfirmationStatuses.AwaitingDeliverer => deal.AuthorDelivererUserId,
            DealConfirmationStatuses.AwaitingDeliveryRequester => deal.AuthorDeliveryRequesterUserId,
            _ => null
        };
        return new DealConfirmationResponse(deal.NegotiationId, status, deal.DealExecutionStatusCode,
            deal.TermsRevision, deal.LatestRevisionId, deal.IsAgreed, deal.AgreedAtUtc, deliverer, requester,
            awaitingUserId, alreadyConfirmed);
    }

    // Відправник отримує код передачі, отримувач — код вручення. Процедура
    // GetDealDeliverySecretForParticipant перевіряє учасника, стан угоди та невикористаний секрет;
    // дубльована тут попередня перевірка лише відсікає очевидні випадки без звернення до БД.
    public async Task<DealCodeResponse> GetCodeAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.GetRequiredAsync(userId, dealId, cancellationToken);
        var stage = deal.MyRoles.Contains(DealParticipantRoles.Sender) ? DeliveryStageService.Handover
            : deal.MyRoles.Contains(DealParticipantRoles.Receiver) ? DeliveryStageService.Delivery
            : throw new DealException(DealErrors.CodesNotAvailableToUser);

        var expectedStatus = stage == DeliveryStageService.Handover ? "AwaitingHandover" : "InTransit";
        if (!deal.IsAgreed || !deal.IsActive || deal.Status != expectedStatus)
            throw new DealException(DealErrors.CodesNotAvailable);

        var encrypted = await DealService.RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.GetDealDeliverySecretForParticipant",
            [BigIntParameter("@NegotiationId", dealId), BigIntParameter("@ActorUserId", userId),
                VarCharParameter("@StageCode", stage, 16)],
            reader => reader.GetFieldValue<byte[]>(reader.GetOrdinal("confirmationTokenEncrypted")), cancellationToken));

        try
        {
            return new DealCodeResponse(dealId, stage, codes.Unprotect(encrypted));
        }
        catch (CryptographicException)
        {
            throw new DealException(DealErrors.CodesNotAvailable);
        }
    }
}
