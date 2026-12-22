namespace PassByBack.Models.Views;

/// <summary>Учасник доставки (Sender/Receiver) з джерелом, станом підтвердження та контактом. Номер маскується перед видачею.</summary>
public sealed class DealParticipantDetails
{
    public long NegotiationId { get; set; }
    public long ParticipantId { get; set; }
    public long? UserId { get; set; }
    public string? ParticipantRoleCode { get; set; }
    public string? ParticipantStatusCode { get; set; }
    public string? ParticipantSourceCode { get; set; }
    public long? PhoneParticipantId { get; set; }
    public long? TrustedConnectionId { get; set; }
    public string? FirstName { get; set; }
    public string? LastName { get; set; }
    public string? PhoneNumber { get; set; }
    public bool? IsDeliveryRequester { get; set; }
}
