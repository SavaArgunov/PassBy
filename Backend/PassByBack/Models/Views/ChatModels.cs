namespace PassByBack.Models.Views;

/// <summary>Рядок dbo.vInteractionContextDetails: взаємодія, політика чату й архівність.</summary>
public sealed class InteractionContextDetails
{
    public long InteractionContextId { get; set; }
    public DateTime InteractionStartAtUtc { get; set; }
    public long DelivererIntentId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public string RequestInitiatorCode { get; set; } = null!;
    public string InteractionStatusCode { get; set; } = null!;
    public int? MaxNumberMessages { get; set; }
    public long? MessageCount { get; set; }
    public bool? IsArchived { get; set; }
    public bool? CanSendMessage { get; set; }
}

/// <summary>Рядок dbo.vInteractionParticipant: належність особи до взаємодії.</summary>
public sealed class InteractionParticipantDetails
{
    public long InteractionContextId { get; set; }
    public long? NegotiationId { get; set; }
    public long? UserId { get; set; }
    public long? ParticipantId { get; set; }
    public string? ParticipantRoleCode { get; set; }
    public string? ParticipantStatusCode { get; set; }
    public string? InteractionParticipantRoleCode { get; set; }
}

/// <summary>Рядок dbo.UserMessage (лише читання; запис виконує dbo.SendUserMessage).</summary>
public sealed class UserMessageRow
{
    public long UserMessageId { get; set; }
    public string UserMessageText { get; set; } = null!;
    public DateTime SentAtUtc { get; set; }
    public long InteractionContextId { get; set; }
    public long AuthorUserId { get; set; }
}
