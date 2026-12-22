using NetTopologySuite.Geometries;

namespace PassByBack.Models.Views;

/// <summary>Рядок представлення dbo.vDeliveryRequesterIntentDetails (Order замовника з посилкою).</summary>
public class DeliveryRequesterIntentDetails
{
    public long DeliveryRequesterIntentId { get; set; }

    public long AuthorDeliveryRequesterUserId { get; set; }

    public long DeliveryRequesterShipmentId { get; set; }

    public Point ReceivingCoordinates { get; set; } = null!;

    public Point DestinationCoordinates { get; set; } = null!;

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

    public bool? IsAvailableAsTarget { get; set; }

    public bool? IsAvailableAsInitiator { get; set; }
}
