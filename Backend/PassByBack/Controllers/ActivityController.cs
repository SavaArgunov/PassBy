using System.ComponentModel.DataAnnotations;
using System.Globalization;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using PassByBack.Authorization;
using PassByBack.Data;

namespace PassByBack.Controllers;

[ApiController]
[Authorize]
[Route("api/activity")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class ActivityController(AppDbContext db) : ControllerBase
{
    private long UserId => long.Parse(User.FindFirst("sub")!.Value, CultureInfo.InvariantCulture);

    [HttpGet("chats")]
    [Authorize(Roles = AppRoles.Deliverer + "," + AppRoles.DeliveryRequester)]
    public async Task<IActionResult> Chats([FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 20, CancellationToken cancellationToken = default)
    {
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var items = await db.Database.SqlQuery<ChatItem>($"""
            SELECT c.interactionContextId, c.interactionStartAtUtc, c.delivererIntentId,
                   c.deliveryRequesterIntentId, c.requestInitiatorCode, c.interactionStatusCode,
                   c.messageCount, c.canSendMessage
            FROM dbo.vInteractionContextDetails AS c
            WHERE c.isArchived = 0 AND c.canSendMessage = 1
              AND EXISTS (SELECT 1 FROM dbo.vInteractionParticipant AS p
                  WHERE p.interactionContextId = c.interactionContextId AND p.userId = {UserId}
                    AND p.participantStatusCode = 'Active')
            ORDER BY c.interactionStartAtUtc DESC, c.interactionContextId DESC
            OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var item in items) item.InteractionStartAtUtc = DateTime.SpecifyKind(item.InteractionStartAtUtc, DateTimeKind.Utc);
        return Ok(new { items = items.Take(pageSize), page, pageSize, hasMore = items.Count > pageSize });
    }

    [HttpGet("shipments")]
    [Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
    public async Task<IActionResult> Shipments([FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 20, CancellationToken cancellationToken = default)
    {
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var items = await db.Database.SqlQuery<ShipmentItem>($"""
            SELECT deliveryRequesterShipmentId, shipmentName, shipmentDescription, shipmentWeight,
                   shipmentLength, shipmentDepth, shipmentHeight
            FROM dbo.DeliveryRequesterShipment
            WHERE ownerDeliveryRequesterUserId = {UserId}
            ORDER BY deliveryRequesterShipmentId DESC OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        return Ok(new { items = items.Take(pageSize), page, pageSize, hasMore = items.Count > pageSize });
    }

    [HttpGet("requester/orders")]
    [Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
    public async Task<IActionResult> RequesterOrders([FromQuery] string? status,
        [FromQuery, Range(1, 1000000)] int page = 1, [FromQuery, Range(1, 100)] int pageSize = 20,
        [FromQuery] bool onlyAvailableAsInitiator = false, CancellationToken cancellationToken = default)
    {
        if (status is not null && status is not ("Draft" or "Private" or "Published" or "Cancelled"))
            return BadRequest(new { message = "Unknown order status" });
        var offset = (page - 1) * pageSize;
        var count = pageSize + 1;
        var items = await db.Database.SqlQuery<RequesterOrderItem>($"""
            SELECT deliveryRequesterIntentId, deliveryRequesterShipmentId,
                   receivingCoordinates.Lat AS receivingLatitude, receivingCoordinates.Long AS receivingLongitude,
                   destinationCoordinates.Lat AS destinationLatitude, destinationCoordinates.Long AS destinationLongitude,
                   minPriceWithoutCommission, maxPriceWithoutCommission, createdAtUtc, orderStatusCode,
                   shipmentName, shipmentDescription, shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight
            FROM dbo.vDeliveryRequesterIntentDetails
            WHERE authorDeliveryRequesterUserId = {UserId} AND ({status} IS NULL OR orderStatusCode = {status})
              AND ({onlyAvailableAsInitiator} = 0 OR isAvailableAsInitiator = 1)
            ORDER BY createdAtUtc DESC, deliveryRequesterIntentId DESC OFFSET {offset} ROWS FETCH NEXT {count} ROWS ONLY
            """).ToListAsync(cancellationToken);
        foreach (var item in items) item.CreatedAtUtc = DateTime.SpecifyKind(item.CreatedAtUtc, DateTimeKind.Utc);
        return Ok(new { items = items.Take(pageSize), page, pageSize, hasMore = items.Count > pageSize });
    }
}

public sealed class ChatItem
{
    public long InteractionContextId { get; set; }
    public DateTime InteractionStartAtUtc { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = null!;
    public string InteractionStatusCode { get; set; } = null!;
    public long? MessageCount { get; set; }
    public bool? CanSendMessage { get; set; }
}

public sealed class ShipmentItem
{
    public long DeliveryRequesterShipmentId { get; set; }
    public string ShipmentName { get; set; } = null!;
    public string? ShipmentDescription { get; set; }
    public decimal ShipmentWeight { get; set; }
    public decimal ShipmentLength { get; set; }
    public decimal ShipmentDepth { get; set; }
    public decimal ShipmentHeight { get; set; }
}

public sealed class RequesterOrderItem
{
    public long DeliveryRequesterIntentId { get; set; }
    public long DeliveryRequesterShipmentId { get; set; }
    public double ReceivingLatitude { get; set; }
    public double ReceivingLongitude { get; set; }
    public double DestinationLatitude { get; set; }
    public double DestinationLongitude { get; set; }
    public decimal? MinPriceWithoutCommission { get; set; }
    public decimal? MaxPriceWithoutCommission { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public string OrderStatusCode { get; set; } = null!;
    public string ShipmentName { get; set; } = null!;
    public string? ShipmentDescription { get; set; }
    public decimal ShipmentWeight { get; set; }
    public decimal ShipmentLength { get; set; }
    public decimal ShipmentDepth { get; set; }
    public decimal ShipmentHeight { get; set; }
}
