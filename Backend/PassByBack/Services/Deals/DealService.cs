using System.Text.Json;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

public sealed class DealService(AppDbContext db)
{
    public async Task<DealResponse> CreateAsync(
        long userId, CreateDealRequest request, CancellationToken cancellationToken)
    {
        _ = await FindInteractionRoleAsync(userId, request.InteractionContextId, cancellationToken);
        var dealId = await ProposeAsync(userId, request.InteractionContextId, request, null, cancellationToken);
        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    public async Task<DealResponse?> GetAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await FindVisibleReadAsync(userId, dealId, cancellationToken);
        return deal is null ? null : ToResponse(deal, userId);
    }

    /// <summary>Актуальний стан підтвердження участі відправника й отримувача угоди.</summary>
    public async Task<DealParticipantsResponse> GetParticipantsAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);
        var rows = await ReadAsync(() => db.DealParticipantDetails.AsNoTracking()
            .Where(x => x.NegotiationId == dealId).ToListAsync(cancellationToken), cancellationToken);

        var isRequester = deal.AuthorDeliveryRequesterUserId == userId;
        DealParticipantStateResponse? Find(string role) => rows
            .Where(x => x.ParticipantRoleCode == role)
            .Select(x => new DealParticipantStateResponse(
                x.ParticipantId, x.ParticipantRoleCode, x.ParticipantSourceCode, x.ParticipantStatusCode,
                x.ParticipantStatusCode == "Active", x.IsDeliveryRequester ?? false, x.UserId,
                x.PhoneParticipantId, x.TrustedConnectionId, x.FirstName, x.LastName,
                isRequester ? x.PhoneNumber : MaskPhone(x.PhoneNumber)))
            .FirstOrDefault();

        var sender = Find(DealParticipantRoles.Sender);
        var receiver = Find(DealParticipantRoles.Receiver);
        var unconfirmed = new List<string>(2);
        if (sender is not { IsConfirmed: true }) unconfirmed.Add(DealParticipantRoles.Sender);
        if (receiver is not { IsConfirmed: true }) unconfirmed.Add(DealParticipantRoles.Receiver);
        return new DealParticipantsResponse(dealId, sender, receiver, unconfirmed.Count == 0, unconfirmed);
    }

    /// <summary>Стан підтвердження телефонного запрошення; доступний лише замовнику, який його створив.</summary>
    public async Task<PhoneParticipantStatusResponse> GetPhoneParticipantAsync(
        long userId, long phoneParticipantId, CancellationToken cancellationToken)
    {
        var row = await ReadAsync(() => db.DealPhoneParticipantDetails.AsNoTracking()
            .Where(x => x.PhoneParticipantId == phoneParticipantId && x.RequestedByUserId == userId)
            .SingleOrDefaultAsync(cancellationToken), cancellationToken)
            ?? throw new DealException(DealErrors.PhoneParticipantNotFound);
        var status = row.ParticipantStatusCode ?? "Pending";
        return new PhoneParticipantStatusResponse(row.PhoneParticipantId, status, status == "Active",
            row.PhoneNumber, row.FirstName, row.LastName, row.CreatedAtUtc, row.ConfirmedAtUtc, row.CancelledAtUtc);
    }

    internal static string? MaskPhone(string? phone) =>
        phone is { Length: > 6 } ? phone[..4] + new string('*', phone.Length - 6) + phone[^2..] : phone is null ? null : "***";

    public async Task<IReadOnlyList<DealResponse>> GetAllAsync(long userId, bool? active, CancellationToken cancellationToken)
    {
        var rows = await ReadAsync(() => VisibleTo(userId, active: active).ToListAsync(cancellationToken), cancellationToken);
        return rows.Select(x => ToResponse(x, userId)).ToList();
    }

    public async Task<DealResponse> UpdateTermsAsync(long userId, long dealId, UpdateDealTermsRequest request,
        CancellationToken cancellationToken)
    {
        var current = await FindContractingAsync(userId, dealId, cancellationToken);
        var revisionId = RequireRevision(current, request.ExpectedRevisionId, request.ExpectedTermsRevision);
        await ProposeAsync(userId, current.InteractionContextId, request, revisionId, cancellationToken);
        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    private Task<long> ProposeAsync(long userId, long interactionContextId, DealTermsRequest request,
        long? expectedRevisionId, CancellationToken cancellationToken) => RunAsync(() => db.ExecuteProcedureAsync(
        "dbo.ProposeDealRevision",
        [
            BigIntParameter("@InteractionContextId", interactionContextId),
            BigIntParameter("@ActorUserId", userId),
            NVarCharParameter("@ChangesJson", BuildChanges(request), -1),
            BigIntParameter("@ExpectedRevisionId", expectedRevisionId)
        ],
        reader => reader.GetInt64(reader.GetOrdinal("negotiationId")),
        cancellationToken));

    internal static string BuildChanges(DealTermsRequest request)
    {
        var changes = new Dictionary<string, object>();
        if (request.ReceivingLatitude is double lat && request.ReceivingLongitude is double lon)
            changes["receivingCoordinates"] = FormattableString.Invariant($"POINT ({lon:R} {lat:R})");
        if (request.DestinationLatitude is double destLat && request.DestinationLongitude is double destLon)
            changes["destinationCoordinates"] = FormattableString.Invariant($"POINT ({destLon:R} {destLat:R})");
        if (request.FinalPriceWithoutCommission is decimal price)
            changes["PriceWithoutCommission"] = price;
        if (request.SenderParticipantId is long sender)
            changes["Sender"] = sender;
        if (request.ReceiverParticipantId is long receiver)
            changes["Receiver"] = receiver;
        return JsonSerializer.Serialize(changes);
    }

    /// <summary>Порівнює редакцію, яку бачив клієнт, і передає її фактичний revisionId процедурі.</summary>
    internal static long RequireRevision(CollaborativeDealDetails deal, long? expectedRevisionId, long? expectedTermsRevision)
    {
        if (expectedRevisionId is null && expectedTermsRevision is null)
            throw new DealException(DealErrors.RevisionRequired);
        if (deal.LatestRevisionId is not long revisionId ||
            (expectedRevisionId is not null && expectedRevisionId != revisionId) ||
            (expectedTermsRevision is not null && expectedTermsRevision != deal.TermsRevision))
            throw new DealException(DealErrors.TermsRevisionOutdated);
        return revisionId;
    }

    public async Task<DealResponse> CancelAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        _ = await FindContractingAsync(userId, dealId, cancellationToken);
        await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.FailCollaborativeDeal",
            [BigIntParameter("@CollaborativeDealId", dealId), BigIntParameter("@ActorUserId", userId)],
            reader => reader.GetString(reader.GetOrdinal("dealExecutionStatusCode")), cancellationToken));
        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    public async Task<CreateDealParticipantResponse> CreateParticipantAsync(long userId, long interactionContextId,
        CreateDealParticipantRequest request, CancellationToken cancellationToken)
    {
        if (string.Equals(request.ParticipantSourceCode?.Trim(), "PhoneParticipant", StringComparison.OrdinalIgnoreCase))
            throw new DealException(DealErrors.PhoneInvitationsDisabled);
        var role = await FindInteractionRoleAsync(userId, interactionContextId, cancellationToken);
        if (role != DealParticipantRoles.DeliveryRequester)
            throw new DealException(DealErrors.RequesterOnly);

        return await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.CreateDealParticipant",
            [
                BigIntParameter("@InteractionContextId", interactionContextId),
                BigIntParameter("@ActorUserId", userId),
                VarCharParameter("@ParticipantSourceCode", request.ParticipantSourceCode, 64),
                BigIntParameter("@TrustedConnectionId", request.TrustedConnectionId),
                NVarCharParameter("@PhoneNumber", request.PhoneNumber, 4000)
            ],
            reader => new CreateDealParticipantResponse(
                reader.GetInt64(reader.GetOrdinal("participantId")),
                reader.GetString(reader.GetOrdinal("participantSourceCode")),
                reader.GetString(reader.GetOrdinal("participantStatusCode")),
                reader.GetInt64(reader.GetOrdinal("requesterUserId")),
                reader.IsDBNull(reader.GetOrdinal("trustedConnectionId")) ? null : reader.GetInt64(reader.GetOrdinal("trustedConnectionId")),
                reader.IsDBNull(reader.GetOrdinal("phoneParticipantId")) ? null : reader.GetInt64(reader.GetOrdinal("phoneParticipantId"))),
            cancellationToken));
    }

    // Перевірка права доступу перед викликом процедури, щоб не розкривати стан чужої взаємодії.
    private async Task<string> FindInteractionRoleAsync(long userId, long interactionContextId, CancellationToken cancellationToken)
    {
        var roles = await ReadAsync(() => db.Database.SqlQuery<string>($"""
            SELECT DISTINCT interactionParticipantRoleCode AS [Value]
            FROM dbo.vInteractionParticipant
            WHERE interactionContextId = {interactionContextId}
              AND userId = {userId}
              AND participantStatusCode = 'Active'
              AND interactionParticipantRoleCode IN ('Deliverer', 'DeliveryRequester')
            """).ToListAsync(cancellationToken), cancellationToken);
        return roles.Count == 1 ? roles[0] : throw new DealException(DealErrors.InteractionNotFound);
    }

    public async Task<DealResponse> SelectPaymentMethodAsync(long userId, long dealId, long paymentMethodId,
        CancellationToken cancellationToken)
    {
        _ = await FindContractingAsync(userId, dealId, cancellationToken);
        await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.SelectDealPaymentMethod",
            [BigIntParameter("@NegotiationId", dealId), BigIntParameter("@ActorUserId", userId),
                BigIntParameter("@PaymentMethodId", paymentMethodId)],
            reader => reader.GetInt64(reader.GetOrdinal("choicedPaymentMethodId")), cancellationToken));
        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    private sealed record DealRead(CollaborativeDealDetails Deal, long? SenderUserId, long? ReceiverUserId);

    // Авторизація та ідентичність поточних учасників читаються разом з умовами.
    private IQueryable<DealRead> VisibleTo(long userId, long? dealId = null, bool? active = null) =>
        from deal in db.CollaborativeDealDetails.AsNoTracking()
        where (dealId == null || deal.NegotiationId == dealId) && (active == null || deal.IsActive == active)
        join sender in db.DealParticipantDetails.AsNoTracking().Where(p => p.ParticipantRoleCode == "Sender")
            on new { deal.NegotiationId, ParticipantId = deal.SenderParticipantId }
            equals new { sender.NegotiationId, ParticipantId = (long?)sender.ParticipantId } into senders
        from sender in senders.DefaultIfEmpty()
        join receiver in db.DealParticipantDetails.AsNoTracking().Where(p => p.ParticipantRoleCode == "Receiver")
            on new { deal.NegotiationId, ParticipantId = deal.ReceiverParticipantId }
            equals new { receiver.NegotiationId, ParticipantId = (long?)receiver.ParticipantId } into receivers
        from receiver in receivers.DefaultIfEmpty()
        where deal.AuthorDelivererUserId == userId || deal.AuthorDeliveryRequesterUserId == userId ||
              (sender.UserId == userId && sender.ParticipantStatusCode == "Active") ||
              (receiver.UserId == userId && receiver.ParticipantStatusCode == "Active")
        orderby deal.CreatedAtUtc descending, deal.NegotiationId descending
        select new DealRead(deal, sender.UserId, receiver.UserId);

    private Task<DealRead?> FindVisibleReadAsync(long userId, long dealId, CancellationToken cancellationToken) =>
        ReadAsync(() => VisibleTo(userId, dealId).SingleOrDefaultAsync(cancellationToken),
            cancellationToken);

    internal async Task<CollaborativeDealDetails?> FindVisibleAsync(long userId, long dealId, CancellationToken cancellationToken) =>
        (await FindVisibleReadAsync(userId, dealId, cancellationToken))?.Deal;

    internal async Task<CollaborativeDealDetails> FindContractingAsync(long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await FindVisibleAsync(userId, dealId, cancellationToken) ?? throw new DealException(DealErrors.DealNotFound);
        return deal.AuthorDelivererUserId == userId || deal.AuthorDeliveryRequesterUserId == userId
            ? deal : throw new DealException(DealErrors.NotContractingParty);
    }

    internal async Task<DealResponse> GetRequiredAsync(long userId, long dealId, CancellationToken cancellationToken) =>
        await GetAsync(userId, dealId, cancellationToken) ?? throw new DealException(DealErrors.DealNotFound);

    private static async Task<T> ReadAsync<T>(Func<Task<T>> read, CancellationToken cancellationToken)
    {
        for (var attempt = 1; ; attempt++)
        {
            try { return await read(); }
            catch (SqlException ex) when (ex.Number == 1205 && attempt < 3)
            {
                await Task.Delay(50 * attempt, cancellationToken);
            }
        }
    }

    internal static async Task<T> RunAsync<T>(Func<Task<T>> action)
    {
        try { return await action(); }
        catch (SqlException ex) when (DealErrors.FromSql(ex) is not null)
        {
            throw new DealException(DealErrors.FromSql(ex)!);
        }
    }

    private static DealResponse ToResponse(DealRead row, long userId)
    {
        var deal = row.Deal;
        var roles = new List<string>(2);
        if (deal.AuthorDelivererUserId == userId) roles.Add(DealParticipantRoles.Deliverer);
        if (deal.AuthorDeliveryRequesterUserId == userId) roles.Add(DealParticipantRoles.DeliveryRequester);
        if (row.SenderUserId == userId && deal.SenderParticipantStatusCode == "Active") roles.Add(DealParticipantRoles.Sender);
        if (row.ReceiverUserId == userId && deal.ReceiverParticipantStatusCode == "Active") roles.Add(DealParticipantRoles.Receiver);

        return new DealResponse(deal.NegotiationId, deal.InteractionContextId, deal.DelivererIntentId,
            deal.DeliveryRequesterIntentId,
            new DealParticipants(deal.AuthorDelivererUserId, deal.AuthorDeliveryRequesterUserId,
                row.SenderUserId, row.ReceiverUserId, deal.SenderParticipantId, deal.ReceiverParticipantId,
                deal.SenderParticipantStatusCode, deal.ReceiverParticipantStatusCode, deal.AreDeliveryParticipantsActive),
            new DealTerms(deal.ReceivingCoordinates?.Y, deal.ReceivingCoordinates?.X,
                deal.DestinationCoordinates?.Y, deal.DestinationCoordinates?.X, deal.FinalPriceWithoutCommission,
                row.SenderUserId, row.ReceiverUserId, deal.SenderParticipantId, deal.ReceiverParticipantId, deal.Currency),
            deal.TermsRevision, deal.LatestRevisionId, deal.LastProposedByUserId, deal.LastProposedAtUtc,
            deal.DealExecutionStatusCode, deal.IsAgreed, deal.AgreedAtUtc, deal.IsActive, deal.IsFinalized,
            deal.CreatedAtUtc, deal.CancelledAtUtc, deal.CancelledByUserId, deal.HasDealInconsistency, deal.IsExecutionBlocked,
            new DealPaymentState(deal.RelevantCommissionRate, deal.CommissionAmount, deal.FinalPriceWithCommission,
                deal.IsDeliveryRequesterPaymentMethodSelected, deal.IsDelivererPaymentMethodSelected,
                deal.IsAuthorizationSucceeded, deal.IsSettlementSucceeded, deal.IsCourierPayoutSucceeded,
                deal.IsPaymentOutcomeUncertain, deal.HasPaymentInconsistency, deal.NextPaymentOperationCode), roles);
    }
}
