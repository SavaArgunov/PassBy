using NetTopologySuite.Geometries;

namespace PassByBack.Models.Views;

/// <summary>Поточний стан переговорів та угоди з dbo.vCollaborativeDealDetails.</summary>
public sealed class CollaborativeDealDetails
{
    public long NegotiationId { get; set; }
    public long InteractionContextId { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public long AuthorDelivererUserId { get; set; }
    public long AuthorDeliveryRequesterUserId { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public long? LatestRevisionId { get; set; }
    public long TermsRevision { get; set; }
    public DateTime? LastProposedAtUtc { get; set; }
    public long? LastProposedByUserId { get; set; }
    public bool DelivererAccepted { get; set; }
    public bool DeliveryRequesterAccepted { get; set; }
    public DateTime? AgreedAtUtc { get; set; }
    public bool IsAgreed { get; set; }
    public Point? ReceivingCoordinates { get; set; }
    public Point? DestinationCoordinates { get; set; }
    public decimal? FinalPriceWithoutCommission { get; set; }
    public string Currency { get; set; } = null!;
    public long? SenderParticipantId { get; set; }
    public long? ReceiverParticipantId { get; set; }
    public string? SenderParticipantStatusCode { get; set; }
    public string? ReceiverParticipantStatusCode { get; set; }
    public bool AreDeliveryParticipantsActive { get; set; }
    public bool IsHandoverConfirmed { get; set; }
    public DateTime? HandoverConfirmedAtUtc { get; set; }
    public long? HandoverConfirmedByUserId { get; set; }
    public bool IsDeliveryConfirmed { get; set; }
    public DateTime? DeliveryConfirmedAtUtc { get; set; }
    public long? DeliveryConfirmedByUserId { get; set; }
    public decimal? RelevantCommissionRate { get; set; }
    public decimal? CommissionAmount { get; set; }
    public decimal? FinalPriceWithCommission { get; set; }
    public bool IsDeliveryRequesterPaymentMethodSelected { get; set; }
    public bool IsDelivererPaymentMethodSelected { get; set; }
    public bool IsAuthorizationSucceeded { get; set; }
    public bool IsSettlementSucceeded { get; set; }
    public bool IsCourierPayoutSucceeded { get; set; }
    public bool IsPaymentOutcomeUncertain { get; set; }
    public bool HasPaymentInconsistency { get; set; }
    public string? NextPaymentOperationCode { get; set; }
    public string? DealExecutionStatusCode { get; set; }
    public bool IsActive { get; set; }
    public bool IsFinalized { get; set; }
    public DateTime? CancelledAtUtc { get; set; }
    public long? CancelledByUserId { get; set; }
    public bool HasDealInconsistency { get; set; }
    public bool IsExecutionBlocked { get; set; }
}
