using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace PassByBack.DTO.Interactions;

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record CreateInteractionRequest(
    [param: Required, StringLength(64)] string RequestInitiatorCode,
    [param: Range(typeof(long), "1", "9223372036854775807")] long InitiatorOrderId,
    [param: Range(typeof(long), "1", "9223372036854775807")] long TargetOrderId);

public sealed record InteractionResponse(long InteractionContextId, long DelivererIntentId,
    long DeliveryRequesterIntentId, string RequestInitiatorCode, string InteractionStatusCode);
public sealed record InteractionPage(IReadOnlyList<InteractionResponse> Items, int Page, int PageSize, bool HasMore);

// Used internally to determine whether the caller is the target of an interaction.
public sealed record VisibleInteraction(InteractionResponse Interaction, string ActorRole);
