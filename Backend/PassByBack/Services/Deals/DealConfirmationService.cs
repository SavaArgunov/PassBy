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

    // Наявна процедура дозволяє отримати шифротекст виключно для перевірки кур'єром.
    // Відновлення й видача коду учаснику потребують окремого узгодженого механізму.
    public async Task EnsureCodesAvailableAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await deals.GetRequiredAsync(userId, dealId, cancellationToken);
        if (!deal.MyRoles.Contains(DealParticipantRoles.Sender) && !deal.MyRoles.Contains(DealParticipantRoles.Receiver))
            throw new DealException(DealErrors.CodesNotAvailableToUser);
        if (!deal.IsAgreed || !deal.IsActive)
            throw new DealException(DealErrors.CodesNotAvailable);
        throw new DealException(DealErrors.CodeIssuanceUnavailable);
    }
}
