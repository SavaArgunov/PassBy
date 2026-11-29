using NetTopologySuite.Geometries;

namespace PassByBack.Models.Views;

/// <summary>
/// Рядок dbo.vCollaborativeDealDetails: актуальна редакція угоди,
/// її учасники та похідні ознаки погодження.
/// </summary>
public sealed class CollaborativeDealDetails
{
    public long CollaborativeDealId { get; set; }

    public Point ReceivingCoordinates { get; set; } = null!;
    public Point DestinationCoordinates { get; set; } = null!;
    public decimal FinalPriceWithoutCommission { get; set; }

    public DateTime CreatedAtUtc { get; set; }
    public DateTime? AgreedAtUtc { get; set; }
    public string DealExecutionStatusCode { get; set; } = null!;

    public long SenderUserId { get; set; }
    public long ReceiverUserId { get; set; }
    public long LastProposedByUserId { get; set; }

    public long InteractionContextId { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public long DelivererUserId { get; set; }
    public long DeliveryRequesterUserId { get; set; }

    /// <summary>Початок дії поточної редакції рядка (temporal).</summary>
    public DateTime ValidFrom { get; set; }

    public long TermsRevision { get; set; }
    public bool DelivererAccepted { get; set; }
    public bool DeliveryRequesterAccepted { get; set; }
    public bool IsAgreed { get; set; }
    public bool IsActive { get; set; }
    public bool IsFinalized { get; set; }
}
