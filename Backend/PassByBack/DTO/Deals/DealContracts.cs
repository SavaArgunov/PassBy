using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace PassByBack.DTO.Deals;

/// <summary>Зміни умов. Відсутні поля не змінюються; координати передаються парами.</summary>
public abstract class DealTermsRequest : IValidatableObject
{
    [Range(-90, 90)] public double? ReceivingLatitude { get; init; }
    [Range(-180, 180)] public double? ReceivingLongitude { get; init; }
    [Range(-90, 90)] public double? DestinationLatitude { get; init; }
    [Range(-180, 180)] public double? DestinationLongitude { get; init; }
    [Range(typeof(decimal), "0.01", "9999999999999999.99", ParseLimitsInInvariantCulture = true,
        ConvertValueInInvariantCulture = true)]
    public decimal? FinalPriceWithoutCommission { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? SenderParticipantId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? ReceiverParticipantId { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (ReceivingLatitude.HasValue != ReceivingLongitude.HasValue ||
            DestinationLatitude.HasValue != DestinationLongitude.HasValue)
            yield return new ValidationResult("Both latitude and longitude must be provided for each point.");

        if (FinalPriceWithoutCommission is decimal price && decimal.Round(price, 2) != price)
            yield return new ValidationResult("Price must have at most two decimal places.", [nameof(FinalPriceWithoutCommission)]);

        if (ReceivingLatitude is null && DestinationLatitude is null && FinalPriceWithoutCommission is null &&
            SenderParticipantId is null && ReceiverParticipantId is null)
            yield return new ValidationResult("At least one deal field must be provided.");
    }
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class CreateDealRequest : DealTermsRequest
{
    [Range(typeof(long), "1", "9223372036854775807")]
    public long InteractionContextId { get; init; }
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class UpdateDealTermsRequest : DealTermsRequest
{
    [Range(typeof(long), "1", "9223372036854775807")]
    public long? ExpectedRevisionId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")]
    public long? ExpectedTermsRevision { get; init; }
}

public sealed record DealTerms(
    double? ReceivingLatitude,
    double? ReceivingLongitude,
    double? DestinationLatitude,
    double? DestinationLongitude,
    decimal? FinalPriceWithoutCommission,
    long? SenderUserId,
    long? ReceiverUserId,
    long? SenderParticipantId,
    long? ReceiverParticipantId,
    string Currency);

public sealed record DealParticipants(
    long DelivererUserId,
    long DeliveryRequesterUserId,
    long? SenderUserId,
    long? ReceiverUserId,
    long? SenderParticipantId,
    long? ReceiverParticipantId,
    string? SenderParticipantStatus,
    string? ReceiverParticipantStatus,
    bool AreDeliveryParticipantsActive);

public sealed record DealPaymentState(
    decimal? RelevantCommissionRate,
    decimal? CommissionAmount,
    decimal? FinalPriceWithCommission,
    bool IsDeliveryRequesterPaymentMethodSelected,
    bool IsDelivererPaymentMethodSelected,
    bool IsAuthorizationSucceeded,
    bool IsSettlementSucceeded,
    bool IsCourierPayoutSucceeded,
    bool IsPaymentOutcomeUncertain,
    bool HasPaymentInconsistency,
    string? NextPaymentOperationCode);

public sealed record DealResponse(
    long DealId,
    long InteractionContextId,
    long DelivererIntentId,
    long DeliveryRequesterIntentId,
    DealParticipants Participants,
    DealTerms Terms,
    long TermsRevision,
    long? LatestRevisionId,
    long? LastProposedByUserId,
    DateTime? LastProposedAtUtc,
    string? Status,
    bool IsAgreed,
    DateTime? AgreedAtUtc,
    bool IsActive,
    bool IsFinalized,
    DateTime CreatedAtUtc,
    DateTime? CancelledAtUtc,
    long? CancelledByUserId,
    bool HasDealInconsistency,
    bool IsExecutionBlocked,
    DealPaymentState Payment,
    IReadOnlyList<string> MyRoles);

public static class DealParticipantRoles
{
    public const string Deliverer = "Deliverer";
    public const string DeliveryRequester = "DeliveryRequester";
    public const string Sender = "Sender";
    public const string Receiver = "Receiver";
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ConfirmDealRequest(
    [Range(typeof(long), "1", "9223372036854775807")] long? ExpectedRevisionId = null,
    [Range(typeof(long), "1", "9223372036854775807")] long? ExpectedTermsRevision = null);

public static class DealConfirmationStatuses
{
    public const string AwaitingDeliverer = "AwaitingDeliverer";
    public const string AwaitingDeliveryRequester = "AwaitingDeliveryRequester";
    public const string Agreed = "Agreed";
    public const string Cancelled = "Cancelled";
}

public sealed record PartyConfirmation(long UserId, bool Confirmed, DateTime? ConfirmedAtUtc);

/// <summary>Код, який учасник показує (QR) на етапі: Handover для відправника, Delivery для отримувача.</summary>
public sealed record DealCodeResponse(long DealId, string Stage, string Code);

public sealed record DealConfirmationResponse(
    long DealId,
    string? ConfirmationStatus,
    string? DealStatus,
    long TermsRevision,
    long? LatestRevisionId,
    bool IsAgreed,
    DateTime? AgreedAtUtc,
    PartyConfirmation Deliverer,
    PartyConfirmation DeliveryRequester,
    long? AwaitingUserId,
    bool? AlreadyConfirmed = null);

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record CreateDealParticipantRequest(
    [Required, StringLength(64)] string ParticipantSourceCode,
    [Range(typeof(long), "1", "9223372036854775807")] long? TrustedConnectionId = null,
    [StringLength(16), RegularExpression(@"\A\+[1-9][0-9]{1,14}\z")] string? PhoneNumber = null) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (ParticipantSourceCode == "PhoneParticipant" &&
            (string.IsNullOrEmpty(PhoneNumber) || TrustedConnectionId.HasValue))
            yield return new ValidationResult("PhoneParticipant requires only an E.164 phone number.");
    }
}

public sealed record PhoneInvitationStatus(long DealId, long ParticipantId, string Role,
    string ParticipantStatusCode, string LinkStatus, DateTime? ExpiresAtUtc);

public sealed record PhoneInvitationLink(string InvitationUrl, DateTime ExpiresAtUtc)
{
    public override string ToString() => nameof(PhoneInvitationLink);
}

public sealed record CreateDealParticipantResponse(
    long ParticipantId,
    string ParticipantSourceCode,
    string ParticipantStatusCode,
    long RequesterUserId,
    long? TrustedConnectionId,
    long? PhoneParticipantId);

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record SelectDealPaymentMethodRequest(
    [Range(typeof(long), "1", "9223372036854775807")] long PaymentMethodId);

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ChangeDeliveryStageRequest(
    [Required, StringLength(64)] string Stage,
    [StringLength(32)] string? PickupCode = null);

public sealed record DeliveryStageChangeResponse(
    int Sequence,
    string? PreviousStage,
    string Stage,
    DateTime ChangedAtUtc,
    long ChangedByUserId);

public sealed record DeliveryStageResponse(
    long DealId,
    string? DealStatus,
    string? CurrentStage,
    DeliveryStageChangeResponse? LastChange);

public sealed record DeliveryStageHistoryResponse(
    long DealId,
    IReadOnlyList<DeliveryStageChangeResponse> Changes);

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ConfirmDeliveryCompletionRequest(
    [StringLength(32)] string? DeliveryCode = null);

/// <summary>Факт вручення отримувачу, незалежно від подальшої виплати.</summary>
public sealed record DeliveryCompletionResponse(
    long DealId,
    string? DealStatus,
    bool IsCompleted,
    DateTime? CompletedAtUtc,
    long? ConfirmedByUserId,
    bool? WasRecorded = null);

/// <summary>Стан участі відправника або отримувача. Номер телефону видається повністю лише замовнику.</summary>
public sealed record DealParticipantStateResponse(
    long ParticipantId,
    string? RoleCode,
    string? SourceCode,
    string? StatusCode,
    bool IsConfirmed,
    bool IsDeliveryRequester,
    long? UserId,
    long? PhoneParticipantId,
    long? TrustedConnectionId,
    string? FirstName,
    string? LastName,
    string? PhoneNumber);

public sealed record DealParticipantsResponse(
    long DealId,
    DealParticipantStateResponse? Sender,
    DealParticipantStateResponse? Receiver,
    bool AreAllConfirmed,
    IReadOnlyList<string> UnconfirmedRoles);

public sealed record PhoneParticipantStatusResponse(
    long PhoneParticipantId,
    string StatusCode,
    bool IsConfirmed,
    string PhoneNumber,
    string? FirstName,
    string? LastName,
    DateTime CreatedAtUtc,
    DateTime? ConfirmedAtUtc,
    DateTime? CancelledAtUtc);
