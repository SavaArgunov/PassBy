namespace PassByBack.Models.Views;

/// <summary>Ідентичність поточного учасника доставки без персональних контактних даних.</summary>
public sealed class DealParticipantDetails
{
    public long NegotiationId { get; set; }
    public long ParticipantId { get; set; }
    public long? UserId { get; set; }
    public string? ParticipantRoleCode { get; set; }
    public string? ParticipantStatusCode { get; set; }
}
