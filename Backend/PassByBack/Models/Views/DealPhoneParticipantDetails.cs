namespace PassByBack.Models.Views;

/// <summary>Рядок dbo.vDealPhoneParticipantDetails: телефонне залучення й похідний стан участі.</summary>
public sealed class DealPhoneParticipantDetails
{
    public long PhoneParticipantId { get; set; }
    public string PhoneNumber { get; set; } = null!;
    public string? FirstName { get; set; }
    public string? LastName { get; set; }
    public DateTime CreatedAtUtc { get; set; }
    public DateTime? ConfirmedAtUtc { get; set; }
    public DateTime? CancelledAtUtc { get; set; }
    public long RequestedByUserId { get; set; }
    public string? ParticipantStatusCode { get; set; }
}
