using Microsoft.EntityFrameworkCore;
using PassByBack.Authorization;
using PassByBack.Data;
using PassByBack.DTO.Interactions;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services;

public interface IInteractionService
{
    Task<InteractionResponse?> CreateAsync(long actor, string role, long ownOrder, long targetOrder, CancellationToken ct);
    Task<VisibleInteraction?> GetAsync(long actor, long interactionId, CancellationToken ct);
    Task<InteractionPage> ListPendingAsync(long actor, bool deliverer, bool requester, bool incoming, int page, int pageSize, CancellationToken ct);
    Task<InteractionResponse> RespondAsync(long actor, VisibleInteraction current, bool accept, CancellationToken ct);
}

public sealed class InteractionService(AppDbContext db) : IInteractionService
{
    public async Task<InteractionResponse?> CreateAsync(long actor, string role, long ownOrder, long targetOrder, CancellationToken ct)
    {
        var dId = role == AppRoles.Deliverer ? ownOrder : targetOrder;
        var rId = role == AppRoles.DeliveryRequester ? ownOrder : targetOrder;
        // The views are CURRENT. The procedure rechecks all rules atomically after this preliminary check.
        var pairs = await db.Database.SqlQuery<InteractionOrderPair>($"""
            SELECT d.authorDelivererUserId, d.isAvailableAsTarget AS delivererTarget,
                   d.isAvailableAsInitiator AS delivererInitiator,
                   r.authorDeliveryRequesterUserId, r.isAvailableAsTarget AS requesterTarget,
                   r.isAvailableAsInitiator AS requesterInitiator
            FROM dbo.vDelivererIntentDetails d CROSS JOIN dbo.vDeliveryRequesterIntentDetails r
            WHERE d.delivererIntentId = {dId} AND r.deliveryRequesterIntentId = {rId}
            """).ToListAsync(ct);
        var pair = pairs.SingleOrDefault();
        if (pair is null || pair.AuthorDelivererUserId == pair.AuthorDeliveryRequesterUserId ||
            (role == AppRoles.Deliverer && (pair.AuthorDelivererUserId != actor || pair.DelivererInitiator != true || pair.RequesterTarget != true)) ||
            (role == AppRoles.DeliveryRequester && (pair.AuthorDeliveryRequesterUserId != actor || pair.RequesterInitiator != true || pair.DelivererTarget != true)))
            return null;

        return await db.ExecuteProcedureAsync("dbo.CreateInteractionContext",
            [VarCharParameter("@RequestInitiatorCode", role, 64), BigIntParameter("@InitiatorUserId", actor),
             BigIntParameter("@TargetOrderId", targetOrder), BigIntParameter("@InitiatorOrderId", ownOrder)],
            reader => new InteractionResponse(reader.GetInt64(reader.GetOrdinal("interactionContextId")),
                reader.GetInt64(reader.GetOrdinal("delivererIntentId")), reader.GetInt64(reader.GetOrdinal("deliveryRequesterIntentId")),
                role, reader.GetString(reader.GetOrdinal("interactionStatusCode"))), ct);
    }

    public async Task<VisibleInteraction?> GetAsync(long actor, long interactionId, CancellationToken ct)
    {
        var rows = await db.Database.SqlQuery<InteractionVisibleRow>($"""
            SELECT DISTINCT c.interactionContextId, c.delivererIntentId, c.deliveryRequesterIntentId,
                   c.requestInitiatorCode, c.interactionStatusCode, p.interactionParticipantRoleCode AS actorRole
            FROM dbo.vInteractionContextDetails c
            JOIN dbo.vInteractionParticipant p ON p.interactionContextId = c.interactionContextId
            WHERE c.interactionContextId = {interactionId} AND p.userId = {actor}
              AND p.participantStatusCode = 'Active'
              AND p.interactionParticipantRoleCode IN ('Deliverer','DeliveryRequester')
            """).ToListAsync(ct);
        var row = rows.SingleOrDefault();
        return row is null ? null : new VisibleInteraction(new InteractionResponse(row.InteractionContextId,
            row.DelivererIntentId, row.DeliveryRequesterIntentId, row.RequestInitiatorCode, row.InteractionStatusCode), row.ActorRole);
    }

    public async Task<InteractionPage> ListPendingAsync(long actor, bool deliverer, bool requester, bool incoming, int page, int pageSize, CancellationToken ct)
    {
        var offset = (page - 1) * pageSize;
        var take = pageSize + 1;
        var rows = await db.Database.SqlQuery<InteractionListRow>($"""
            SELECT c.interactionContextId, c.delivererIntentId, c.deliveryRequesterIntentId,
                   c.requestInitiatorCode, c.interactionStatusCode
            FROM dbo.vInteractionContextDetails c
            WHERE c.interactionStatusCode = 'Unilateral'
              AND EXISTS (SELECT 1 FROM dbo.vInteractionParticipant p
                  WHERE p.interactionContextId = c.interactionContextId AND p.userId = {actor}
                    AND p.participantStatusCode = 'Active'
                    AND (({deliverer} = CAST(1 AS bit) AND p.interactionParticipantRoleCode = 'Deliverer')
                      OR ({requester} = CAST(1 AS bit) AND p.interactionParticipantRoleCode = 'DeliveryRequester'))
                    AND (({incoming} = CAST(1 AS bit) AND p.interactionParticipantRoleCode <> c.requestInitiatorCode)
                      OR ({incoming} = CAST(0 AS bit) AND p.interactionParticipantRoleCode = c.requestInitiatorCode)))
            ORDER BY c.interactionStartAtUtc DESC, c.interactionContextId DESC
            OFFSET {offset} ROWS FETCH NEXT {take} ROWS ONLY
            """).ToListAsync(ct);
        return new InteractionPage(rows.Take(pageSize).Select(row => new InteractionResponse(row.InteractionContextId,
            row.DelivererIntentId, row.DeliveryRequesterIntentId, row.RequestInitiatorCode, row.InteractionStatusCode)).ToList(),
            page, pageSize, rows.Count > pageSize);
    }

    public async Task<InteractionResponse> RespondAsync(long actor, VisibleInteraction current, bool accept, CancellationToken ct)
    {
        var response = await db.ExecuteProcedureAsync(accept ? "dbo.AcceptInteractionContext" : "dbo.RejectInteractionContext",
            [BigIntParameter("@InteractionContextId", current.Interaction.InteractionContextId), BigIntParameter("@ResponderUserId", actor)],
            reader => (Id: reader.GetInt64(reader.GetOrdinal("interactionContextId")), Status: reader.GetString(reader.GetOrdinal("interactionStatusCode"))), ct);
        return current.Interaction with { InteractionContextId = response.Id, InteractionStatusCode = response.Status };
    }
}

public sealed class InteractionOrderPair
{
    public long AuthorDelivererUserId { get; set; }
    public bool? DelivererTarget { get; set; }
    public bool? DelivererInitiator { get; set; }
    public long AuthorDeliveryRequesterUserId { get; set; }
    public bool? RequesterTarget { get; set; }
    public bool? RequesterInitiator { get; set; }
}

public sealed class InteractionVisibleRow
{
    public long InteractionContextId { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = "";
    public string InteractionStatusCode { get; set; } = "";
    public string ActorRole { get; set; } = "";
}

public sealed class InteractionListRow
{
    public long InteractionContextId { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = "";
    public string InteractionStatusCode { get; set; } = "";
}
