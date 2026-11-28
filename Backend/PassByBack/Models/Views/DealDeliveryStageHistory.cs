namespace PassByBack.Models.Views;

/// <summary>Рядок dbo.vDealDeliveryStageHistory: один перехід етапу доставки.</summary>
public sealed class DealDeliveryStageHistory
{
    public long DealDeliveryStageChangeId { get; set; }
    public long CollaborativeDealId { get; set; }
    public int StageSequence { get; set; }
    public string? PreviousDeliveryStageCode { get; set; }
    public string DeliveryStageCode { get; set; } = null!;
    public DateTime ChangedAtUtc { get; set; }
    public long ChangedByUserId { get; set; }
    public string? ProblemReason { get; set; }
    public bool IsCurrent { get; set; }
}
