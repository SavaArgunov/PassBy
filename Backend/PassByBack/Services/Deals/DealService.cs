using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Deals;

/// <summary>
/// Угода між кур'єром і замовником (dbo.CollaborativeDeal).
///
/// Умови угоди, їхні редакції та правила змін зберігає й перевіряє БД:
/// CreateCollaborativeDeal, UpdateCollaborativeDealDraft, FailCollaborativeDeal
/// та тригери CollaborativeDeal. Сервіс лише передає дії користувача
/// процедурам і читає результат із vCollaborativeDealDetails.
/// </summary>
public sealed class DealService(AppDbContext db)
{
    public async Task<DealResponse> CreateAsync(
        long userId, CreateDealRequest request, CancellationToken cancellationToken)
    {
        long? senderUserId = request.SenderUserId;
        long? receiverUserId = request.ReceiverUserId;

        if (senderUserId is null || receiverUserId is null)
        {
            var requesterUserId = await GetInteractionRequesterAsync(
                request.InteractionContextId, cancellationToken);

            senderUserId ??= requesterUserId;
            receiverUserId ??= requesterUserId;
        }

        var dealId = await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.CreateCollaborativeDeal",
            [
                BigIntParameter("@InteractionContextId", request.InteractionContextId),
                BigIntParameter("@ActorUserId", userId),
                FloatParameter("@ReceivingLatitude", request.ReceivingLatitude!.Value),
                FloatParameter("@ReceivingLongitude", request.ReceivingLongitude!.Value),
                FloatParameter("@DestinationLatitude", request.DestinationLatitude!.Value),
                FloatParameter("@DestinationLongitude", request.DestinationLongitude!.Value),
                DecimalParameter("@FinalPriceWithoutCommission",
                    request.FinalPriceWithoutCommission!.Value, 18, 2),
                BigIntParameter("@SenderUserId", senderUserId),
                BigIntParameter("@ReceiverUserId", receiverUserId)
            ],
            reader => reader.GetInt64(reader.GetOrdinal("collaborativeDealId")),
            cancellationToken));

        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    public async Task<DealResponse?> GetAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await FindVisibleAsync(userId, dealId, cancellationToken);
        return deal is null ? null : ToResponse(deal, userId);
    }

    public async Task<IReadOnlyList<DealResponse>> GetAllAsync(
        long userId, bool? active, CancellationToken cancellationToken)
    {
        var query = VisibleTo(userId);

        if (active is not null)
        {
            query = query.Where(x => x.IsActive == active.Value);
        }

        var deals = await ReadAsync(() => query
            .OrderByDescending(x => x.CreatedAtUtc)
            .ThenByDescending(x => x.CollaborativeDealId)
            .ToListAsync(cancellationToken));

        return deals.Select(x => ToResponse(x, userId)).ToList();
    }

    public async Task<DealResponse> UpdateTermsAsync(
        long userId, long dealId, UpdateDealTermsRequest request, CancellationToken cancellationToken)
    {
        var current = await FindContractingAsync(userId, dealId, cancellationToken);

        await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.UpdateCollaborativeDealDraft",
            [
                BigIntParameter("@CollaborativeDealId", dealId),
                BigIntParameter("@ActorUserId", userId),
                BigIntParameter("@ExpectedTermsRevision", request.ExpectedTermsRevision),
                FloatParameter("@ReceivingLatitude", request.ReceivingLatitude!.Value),
                FloatParameter("@ReceivingLongitude", request.ReceivingLongitude!.Value),
                FloatParameter("@DestinationLatitude", request.DestinationLatitude!.Value),
                FloatParameter("@DestinationLongitude", request.DestinationLongitude!.Value),
                DecimalParameter("@FinalPriceWithoutCommission",
                    request.FinalPriceWithoutCommission!.Value, 18, 2),
                BigIntParameter("@SenderUserId", request.SenderUserId ?? current.SenderUserId),
                BigIntParameter("@ReceiverUserId", request.ReceiverUserId ?? current.ReceiverUserId)
            ],
            reader => reader.GetInt64(reader.GetOrdinal("termsRevision")),
            cancellationToken));

        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    /// <summary>Скасування чернетки однією зі сторін (Draft → Failed).</summary>
    public async Task<DealResponse> CancelDraftAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        _ = await FindContractingAsync(userId, dealId, cancellationToken);

        await RunAsync(() => db.ExecuteProcedureAsync(
            "dbo.FailCollaborativeDeal",
            [
                BigIntParameter("@CollaborativeDealId", dealId),
                BigIntParameter("@ActorUserId", userId)
            ],
            reader => reader.GetString(reader.GetOrdinal("dealExecutionStatusCode")),
            cancellationToken));

        return await GetRequiredAsync(userId, dealId, cancellationToken);
    }

    internal IQueryable<CollaborativeDealDetails> VisibleTo(long userId) =>
        db.CollaborativeDealDetails.AsNoTracking().Where(x =>
            x.DelivererUserId == userId ||
            x.DeliveryRequesterUserId == userId ||
            x.SenderUserId == userId ||
            x.ReceiverUserId == userId);

    internal Task<CollaborativeDealDetails?> FindVisibleAsync(
        long userId, long dealId, CancellationToken cancellationToken) =>
        ReadAsync(() => VisibleTo(userId).SingleOrDefaultAsync(x => x.CollaborativeDealId == dealId, cancellationToken));

    /// <summary>
    /// Угода, яку користувач може змінювати: він кур'єр або замовник.
    /// Відправник/отримувач-третя особа бачить угоду, але не керує нею (403);
    /// для сторонніх угода не існує (404).
    /// </summary>
    internal async Task<CollaborativeDealDetails> FindContractingAsync(
        long userId, long dealId, CancellationToken cancellationToken)
    {
        var deal = await FindVisibleAsync(userId, dealId, cancellationToken)
            ?? throw new DealException(DealErrors.DealNotFound);

        return deal.DelivererUserId == userId || deal.DeliveryRequesterUserId == userId
            ? deal
            : throw new DealException(DealErrors.NotContractingParty);
    }

    internal async Task<DealResponse> GetRequiredAsync(
        long userId, long dealId, CancellationToken cancellationToken) =>
        await GetAsync(userId, dealId, cancellationToken)
        ?? throw new DealException(DealErrors.DealNotFound);

    /// <summary>
    /// Читання, яке повторюється, якщо SQL Server обрав його жертвою deadlock (1205).
    /// Без READ_COMMITTED_SNAPSHOT читання представлень угоди конкурує з процедурами,
    /// що щойно змінили угоду; втрачати через це вже збережений результат не можна.
    /// </summary>
    internal static async Task<T> ReadAsync<T>(Func<Task<T>> read)
    {
        for (var attempt = 1; ; attempt++)
        {
            try
            {
                return await read();
            }
            catch (SqlException ex) when (ex.Number == 1205 && attempt < 3)
            {
                await Task.Delay(50 * attempt);
            }
        }
    }

    /// <summary>Виконує дію над БД, перетворюючи відомі помилки процедур на DealException.</summary>
    internal static async Task<T> RunAsync<T>(Func<Task<T>> action)
    {
        try
        {
            return await action();
        }
        catch (SqlException ex) when (DealErrors.FromSql(ex) is not null)
        {
            throw new DealException(DealErrors.FromSql(ex)!);
        }
    }

    internal static DealResponse ToResponse(CollaborativeDealDetails deal, long userId)
    {
        var roles = new List<string>(2);
        if (deal.DelivererUserId == userId) roles.Add(DealParticipantRoles.Deliverer);
        if (deal.DeliveryRequesterUserId == userId) roles.Add(DealParticipantRoles.DeliveryRequester);
        if (deal.SenderUserId == userId) roles.Add(DealParticipantRoles.Sender);
        if (deal.ReceiverUserId == userId) roles.Add(DealParticipantRoles.Receiver);

        return new DealResponse(
            deal.CollaborativeDealId,
            deal.InteractionContextId,
            deal.DelivererIntentId,
            deal.DeliveryRequesterIntentId,
            new DealParticipants(
                deal.DelivererUserId,
                deal.DeliveryRequesterUserId,
                deal.SenderUserId,
                deal.ReceiverUserId),
            new DealTerms(
                deal.ReceivingCoordinates.Y,
                deal.ReceivingCoordinates.X,
                deal.DestinationCoordinates.Y,
                deal.DestinationCoordinates.X,
                deal.FinalPriceWithoutCommission,
                deal.SenderUserId,
                deal.ReceiverUserId),
            deal.TermsRevision,
            deal.LastProposedByUserId,
            deal.DealExecutionStatusCode,
            deal.IsAgreed,
            deal.AgreedAtUtc,
            deal.IsActive,
            deal.IsFinalized,
            deal.CreatedAtUtc,
            roles);
    }

    private async Task<long> GetInteractionRequesterAsync(
        long interactionContextId, CancellationToken cancellationToken)
    {
        var requesterUserId = await db.Database
            .SqlQuery<long>($"""
                SELECT r.authorDeliveryRequesterUserId AS [Value]
                FROM dbo.InteractionContext AS ic
                INNER JOIN dbo.DeliveryRequesterIntent AS r
                    ON r.deliveryRequesterIntentId = ic.deliveryRequesterIntentId
                WHERE ic.interactionContextId = {interactionContextId}
                """)
            .ToListAsync(cancellationToken);

        return requesterUserId.Count == 1
            ? requesterUserId[0]
            : throw new DealException(DealErrors.InteractionNotFound);
    }
}
