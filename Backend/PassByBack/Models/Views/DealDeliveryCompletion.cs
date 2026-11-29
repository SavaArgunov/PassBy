namespace PassByBack.Models.Views;

/// <summary>Рядок dbo.vDealDeliveryCompletion: стан завершення доставки угоди.</summary>
public sealed class DealDeliveryCompletion
{
    public long CollaborativeDealId { get; set; }
    public string DealExecutionStatusCode { get; set; } = null!;

    public long? DelivererConfirmedByUserId { get; set; }
    public DateTime? DelivererConfirmedAtUtc { get; set; }

    public long? DeliveryRequesterConfirmedByUserId { get; set; }
    public DateTime? DeliveryRequesterConfirmedAtUtc { get; set; }

    public DateTime? CompletedAtUtc { get; set; }
    public bool IsCompleted { get; set; }
    public string CompletionStatusCode { get; set; } = null!;
}
