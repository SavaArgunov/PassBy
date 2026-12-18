using System.ComponentModel.DataAnnotations;
using System.Globalization;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Data.SqlClient;
using PassByBack.Authorization;
using PassByBack.Data;

namespace PassByBack.Controllers;

[ApiController]
[Authorize(Roles = AppRoles.Deliverer + "," + AppRoles.DeliveryRequester)]
[Route("api/activity/history")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class ActivityHistoryController(AppDbContext db) : ControllerBase
{
    private long UserId => long.Parse(User.FindFirst("sub")!.Value, CultureInfo.InvariantCulture);

    [HttpGet("interactions/{interactionId:long:min(1)}")]
    public async Task<IActionResult> InteractionDetails(long interactionId, CancellationToken cancellationToken)
    {
        // CURRENT interaction and participant access, with each temporal source scoped to t0.
        List<InteractionSnapshotRow> rows;
        try
        {
        rows = await db.Database.SqlQuery<InteractionSnapshotRow>($"""
            SELECT c.interactionContextId, c.interactionStartAtUtc, c.delivererIntentId,
                   c.deliveryRequesterIntentId, c.requestInitiatorCode, c.interactionStatusCode,
                   c.messageCount, c.isArchived, c.canSendMessage,
                   d.delivererIntentId AS snapshotDelivererId,
                   d.startingCoordinates.Lat AS startLatitude, d.startingCoordinates.Long AS startLongitude,
                   d.endCoordinates.Lat AS endLatitude, d.endCoordinates.Long AS endLongitude,
                   d.departureTimeAtUtc, d.availableMaxWeight, d.availableMaxLength, d.availableMaxDepth,
                   d.availableMaxHeight, d.minRewardReceived, d.maxRewardReceived,
                   r.deliveryRequesterIntentId AS snapshotRequesterId,
                   r.receivingCoordinates.Lat AS receivingLatitude, r.receivingCoordinates.Long AS receivingLongitude,
                   r.destinationCoordinates.Lat AS destinationLatitude, r.destinationCoordinates.Long AS destinationLongitude,
                   r.minPriceWithoutCommission, r.maxPriceWithoutCommission, r.deliveryRequesterShipmentId AS snapshotShipmentId,
                   s.deliveryRequesterShipmentId AS foundShipmentId, s.shipmentName, s.shipmentDescription,
                   s.shipmentWeight, s.shipmentLength, s.shipmentDepth, s.shipmentHeight
            FROM dbo.vInteractionContextDetails c
            LEFT JOIN dbo.DelivererIntent FOR SYSTEM_TIME ALL d
              ON d.delivererIntentId = c.delivererIntentId
             AND d.validFrom <= c.interactionStartAtUtc AND c.interactionStartAtUtc < d.validTo
            LEFT JOIN dbo.DeliveryRequesterIntent FOR SYSTEM_TIME ALL r
              ON r.deliveryRequesterIntentId = c.deliveryRequesterIntentId
             AND r.validFrom <= c.interactionStartAtUtc AND c.interactionStartAtUtc < r.validTo
            LEFT JOIN dbo.DeliveryRequesterShipment FOR SYSTEM_TIME ALL s
              ON s.deliveryRequesterShipmentId = r.deliveryRequesterShipmentId
             AND s.validFrom <= c.interactionStartAtUtc AND c.interactionStartAtUtc < s.validTo
            WHERE c.interactionContextId = {interactionId}
              AND EXISTS (SELECT 1 FROM dbo.vInteractionParticipant p
                  WHERE p.interactionContextId = c.interactionContextId AND p.userId = {UserId}
                    AND p.participantStatusCode = 'Active')
            """).ToListAsync(cancellationToken);
        }
        catch (SqlException ex) when (ex.Number == 229)
        {
            return StatusCode(StatusCodes.Status503ServiceUnavailable,
                new { code = "historical_data_access_unavailable", message = "Historical data access is unavailable." });
        }

        if (rows.Count == 0) return NotFound();
        if (rows.Count != 1) throw new InvalidOperationException("Interaction historical data is ambiguous.");
        var row = rows[0];
        return Ok(new
        {
            row.InteractionContextId,
            InteractionStartAtUtc = DateTime.SpecifyKind(row.InteractionStartAtUtc, DateTimeKind.Utc),
            row.DelivererIntentId, row.DeliveryRequesterIntentId, row.RequestInitiatorCode,
            row.InteractionStatusCode, row.MessageCount, row.IsArchived, row.CanSendMessage,
            Historical = new
            {
                DelivererOrder = row.SnapshotDelivererId is null ? null : new
                {
                    row.SnapshotDelivererId, row.StartLatitude, row.StartLongitude, row.EndLatitude, row.EndLongitude,
                    DepartureTimeAtUtc = row.DepartureTimeAtUtc is DateTime departure
                        ? DateTime.SpecifyKind(departure, DateTimeKind.Utc) : (DateTime?)null,
                    row.AvailableMaxWeight, row.AvailableMaxLength, row.AvailableMaxDepth, row.AvailableMaxHeight,
                    row.MinRewardReceived, row.MaxRewardReceived
                },
                RequesterOrder = row.SnapshotRequesterId is null ? null : new
                {
                    row.SnapshotRequesterId, row.ReceivingLatitude, row.ReceivingLongitude,
                    row.DestinationLatitude, row.DestinationLongitude, row.MinPriceWithoutCommission,
                    row.MaxPriceWithoutCommission, row.SnapshotShipmentId
                },
                Shipment = row.FoundShipmentId is null ? null : new
                {
                    row.FoundShipmentId, row.ShipmentName, row.ShipmentDescription,
                    row.ShipmentWeight, row.ShipmentLength, row.ShipmentDepth, row.ShipmentHeight
                },
                Missing = new
                {
                    DelivererOrder = row.SnapshotDelivererId is null,
                    RequesterOrder = row.SnapshotRequesterId is null,
                    Shipment = row.SnapshotRequesterId is null ? (bool?)null : row.FoundShipmentId is null
                }
            }
        });
    }

    [HttpGet("orders")]
    public async Task<IActionResult> Orders([FromQuery, Required] string? role, [FromQuery] string? result,
        [FromQuery, Range(1, 1000000)] int page = 1, [FromQuery, Range(1, 100)] int pageSize = 20,
        CancellationToken cancellationToken = default)
    {
        if (!AppRoles.TryNormalize(role, out var roleCode) || result is not (null or "Fulfilled" or "Cancelled"))
            return BadRequest(new { message = "Unknown role or history result" });
        if (!User.IsInRole(roleCode)) return Forbid();
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var rows = await db.Database.SqlQuery<HistoryOrder>($"""
            SELECT orderId, roleCode, deliveryRequesterShipmentId, createdAtUtc, orderStatusCode,
                   orderHistoryStatusCode, isFulfilled, isCancelled, totalInteractionCount,
                   totalDealCount, fulfilledDealCount, lastDealId, lastDealExecutionStatusCode,
                   hasOrderHistoryInconsistency
            FROM dbo.vUserOrderHistory
            WHERE userId = {UserId} AND roleCode = {roleCode}
              AND ({result} IS NULL OR orderHistoryStatusCode = {result})
            ORDER BY createdAtUtc DESC, orderId DESC OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var row in rows) row.CreatedAtUtc = DateTime.SpecifyKind(row.CreatedAtUtc, DateTimeKind.Utc);
        return Ok(new { items = rows.Take(pageSize), page, pageSize, hasMore = rows.Count > pageSize });
    }

    [HttpGet("orders/{orderId:long:min(1)}/interactions")]
    public async Task<IActionResult> Interactions(long orderId, [FromQuery, Required] string? role,
        [FromQuery, Range(1, 1000000)] int page = 1, [FromQuery, Range(1, 100)] int pageSize = 20,
        CancellationToken cancellationToken = default)
    {
        if (!AppRoles.TryNormalize(role, out var roleCode)) return BadRequest(new { message = "Unknown role" });
        if (!User.IsInRole(roleCode)) return Forbid();
        var owned = await db.Database.SqlQuery<long>($"""
            SELECT delivererIntentId AS [Value] FROM dbo.vDelivererIntentDetails
            WHERE {roleCode} = 'Deliverer' AND authorDelivererUserId = {UserId} AND delivererIntentId = {orderId}
            UNION ALL
            SELECT deliveryRequesterIntentId AS [Value] FROM dbo.vDeliveryRequesterIntentDetails
            WHERE {roleCode} = 'DeliveryRequester' AND authorDeliveryRequesterUserId = {UserId}
              AND deliveryRequesterIntentId = {orderId}
            """).AnyAsync(cancellationToken);
        if (!owned) return NotFound();
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var rows = await db.Database.SqlQuery<HistoryInteraction>($"""
            SELECT c.interactionContextId, c.interactionStartAtUtc, c.delivererIntentId,
                   c.deliveryRequesterIntentId, c.requestInitiatorCode, c.interactionStatusCode,
                   c.messageCount, c.isArchived, c.canSendMessage
            FROM dbo.vInteractionContextDetails c
            WHERE (({roleCode} = 'Deliverer' AND c.delivererIntentId = {orderId})
                OR ({roleCode} = 'DeliveryRequester' AND c.deliveryRequesterIntentId = {orderId}))
              AND EXISTS (SELECT 1 FROM dbo.vInteractionParticipant p
                  WHERE p.interactionContextId = c.interactionContextId AND p.userId = {UserId}
                    AND p.participantStatusCode = 'Active')
            ORDER BY c.interactionStartAtUtc DESC, c.interactionContextId DESC
            OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var row in rows) row.InteractionStartAtUtc = DateTime.SpecifyKind(row.InteractionStartAtUtc, DateTimeKind.Utc);
        return Ok(new { items = rows.Take(pageSize), page, pageSize, hasMore = rows.Count > pageSize });
    }

    [HttpGet("interactions/{interactionId:long:min(1)}/messages")]
    public async Task<IActionResult> Messages(long interactionId, [FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 20, CancellationToken cancellationToken = default)
    {
        var allowed = await db.Database.SqlQuery<long>($"""
            SELECT DISTINCT interactionContextId AS [Value] FROM dbo.vInteractionParticipant
            WHERE interactionContextId = {interactionId} AND userId = {UserId} AND participantStatusCode = 'Active'
            """).AnyAsync(cancellationToken);
        if (!allowed) return NotFound();
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var rows = await db.Database.SqlQuery<HistoryMessage>($"""
            SELECT userMessageId, userMessageText, sentAtUtc, authorUserId
            FROM dbo.UserMessage WHERE interactionContextId = {interactionId}
              AND EXISTS (SELECT 1 FROM dbo.vInteractionParticipant p
                  WHERE p.interactionContextId = {interactionId} AND p.userId = {UserId} AND p.participantStatusCode = 'Active')
            ORDER BY sentAtUtc DESC, userMessageId DESC OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var row in rows) row.SentAtUtc = DateTime.SpecifyKind(row.SentAtUtc, DateTimeKind.Utc);
        return Ok(new { items = rows.Take(pageSize), page, pageSize, hasMore = rows.Count > pageSize });
    }

    [HttpGet("interactions/{interactionId:long:min(1)}/deals")]
    public async Task<IActionResult> Deals(long interactionId, [FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 20, CancellationToken cancellationToken = default)
    {
        var allowed = await db.Database.SqlQuery<long>($"""
            SELECT DISTINCT interactionContextId AS [Value] FROM dbo.vInteractionParticipant
            WHERE interactionContextId = {interactionId} AND userId = {UserId} AND participantStatusCode = 'Active'
            """).AnyAsync(cancellationToken);
        if (!allowed) return NotFound();
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var rows = await db.Database.SqlQuery<HistoryDeal>($"""
            SELECT negotiationId AS dealId, dealExecutionStatusCode AS status, createdAtUtc,
                   isAgreed, isActive, isFinalized, isHandoverConfirmed, isDeliveryConfirmed
            FROM dbo.vCollaborativeDealDetails d
            WHERE interactionContextId = {interactionId}
              AND (authorDelivererUserId = {UserId} OR authorDeliveryRequesterUserId = {UserId}
                OR EXISTS (SELECT 1 FROM dbo.vDealParticipantDetails p
                    WHERE p.negotiationId = d.negotiationId AND p.userId = {UserId} AND p.participantStatusCode = 'Active'))
            ORDER BY createdAtUtc DESC, negotiationId DESC OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var row in rows) row.CreatedAtUtc = DateTime.SpecifyKind(row.CreatedAtUtc, DateTimeKind.Utc);
        return Ok(new { items = rows.Take(pageSize), page, pageSize, hasMore = rows.Count > pageSize });
    }
}

public sealed class InteractionSnapshotRow
{
    public long InteractionContextId { get; set; }
    public DateTime InteractionStartAtUtc { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = null!;
    public string InteractionStatusCode { get; set; } = null!;
    public long? MessageCount { get; set; }
    public bool? IsArchived { get; set; }
    public bool? CanSendMessage { get; set; }
    public long? SnapshotDelivererId { get; set; }
    public double? StartLatitude { get; set; }
    public double? StartLongitude { get; set; }
    public double? EndLatitude { get; set; }
    public double? EndLongitude { get; set; }
    public DateTime? DepartureTimeAtUtc { get; set; }
    [Precision(12, 3)] public decimal? AvailableMaxWeight { get; set; }
    [Precision(12, 3)] public decimal? AvailableMaxLength { get; set; }
    [Precision(12, 3)] public decimal? AvailableMaxDepth { get; set; }
    [Precision(12, 3)] public decimal? AvailableMaxHeight { get; set; }
    [Precision(18, 2)] public decimal? MinRewardReceived { get; set; }
    [Precision(18, 2)] public decimal? MaxRewardReceived { get; set; }
    public long? SnapshotRequesterId { get; set; }
    public double? ReceivingLatitude { get; set; }
    public double? ReceivingLongitude { get; set; }
    public double? DestinationLatitude { get; set; }
    public double? DestinationLongitude { get; set; }
    [Precision(18, 2)] public decimal? MinPriceWithoutCommission { get; set; }
    [Precision(18, 2)] public decimal? MaxPriceWithoutCommission { get; set; }
    public long? SnapshotShipmentId { get; set; }
    public long? FoundShipmentId { get; set; }
    public string? ShipmentName { get; set; }
    public string? ShipmentDescription { get; set; }
    [Precision(12, 3)] public decimal? ShipmentWeight { get; set; }
    [Precision(12, 3)] public decimal? ShipmentLength { get; set; }
    [Precision(12, 3)] public decimal? ShipmentDepth { get; set; }
    [Precision(12, 3)] public decimal? ShipmentHeight { get; set; }
}

public sealed class HistoryOrder
{
    public long OrderId { get; set; }
    public string RoleCode { get; set; } = null!;
    public long? DeliveryRequesterShipmentId { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public string OrderStatusCode { get; set; } = null!;
    public string? OrderHistoryStatusCode { get; set; }
    public bool? IsFulfilled { get; set; }
    public bool? IsCancelled { get; set; }
    public long? TotalInteractionCount { get; set; }
    public long? TotalDealCount { get; set; }
    public long? FulfilledDealCount { get; set; }
    public long? LastDealId { get; set; }
    public string? LastDealExecutionStatusCode { get; set; }
    public bool? HasOrderHistoryInconsistency { get; set; }
}
public sealed class HistoryInteraction
{
    public long InteractionContextId { get; set; }
    public DateTime InteractionStartAtUtc { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = null!;
    public string InteractionStatusCode { get; set; } = null!;
    public long? MessageCount { get; set; }
    public bool? IsArchived { get; set; }
    public bool? CanSendMessage { get; set; }
}
public sealed class HistoryMessage
{
    public long UserMessageId { get; set; }
    public string UserMessageText { get; set; } = null!;
    public DateTime SentAtUtc { get; set; }
    public long AuthorUserId { get; set; }
}
public sealed class HistoryDeal
{
    public long DealId { get; set; }
    public string? Status { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public bool? IsAgreed { get; set; }
    public bool? IsActive { get; set; }
    public bool? IsFinalized { get; set; }
    public bool IsHandoverConfirmed { get; set; }
    public bool IsDeliveryConfirmed { get; set; }
}
