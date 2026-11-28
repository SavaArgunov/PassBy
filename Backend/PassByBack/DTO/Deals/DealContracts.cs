using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace PassByBack.DTO.Deals;

/// <summary>
/// Пропозиція умов нової угоди в межах погодженої (Mutual) взаємодії.
/// Автор пропозиції автоматично погоджується з нею.
/// Якщо відправника чи отримувача не вказано, ним стає замовник.
/// </summary>
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record CreateDealRequest(
    [Range(typeof(long), "1", "9223372036854775807")] long InteractionContextId,
    [Required, Range(-90, 90)] double? ReceivingLatitude,
    [Required, Range(-180, 180)] double? ReceivingLongitude,
    [Required, Range(-90, 90)] double? DestinationLatitude,
    [Required, Range(-180, 180)] double? DestinationLongitude,
    [Required, Range(typeof(decimal), "0", "9999999999999999.99")] decimal? FinalPriceWithoutCommission,
    [Range(typeof(long), "1", "9223372036854775807")] long? SenderUserId = null,
    [Range(typeof(long), "1", "9223372036854775807")] long? ReceiverUserId = null);

/// <summary>
/// Нова редакція умов чернетки. Попередня редакція зберігається
/// в історії угоди, а погодження іншої сторони скидається.
/// ExpectedTermsRevision захищає від перезапису чужих змін.
/// Не вказані відправник/отримувач залишаються без змін.
/// </summary>
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record UpdateDealTermsRequest(
    [Range(typeof(long), "1", "9223372036854775807")] long ExpectedTermsRevision,
    [Required, Range(-90, 90)] double? ReceivingLatitude,
    [Required, Range(-180, 180)] double? ReceivingLongitude,
    [Required, Range(-90, 90)] double? DestinationLatitude,
    [Required, Range(-180, 180)] double? DestinationLongitude,
    [Required, Range(typeof(decimal), "0", "9999999999999999.99")] decimal? FinalPriceWithoutCommission,
    [Range(typeof(long), "1", "9223372036854775807")] long? SenderUserId = null,
    [Range(typeof(long), "1", "9223372036854775807")] long? ReceiverUserId = null);

public sealed record DealTerms(
    double ReceivingLatitude,
    double ReceivingLongitude,
    double DestinationLatitude,
    double DestinationLongitude,
    decimal FinalPriceWithoutCommission,
    long SenderUserId,
    long ReceiverUserId);

public sealed record DealParticipants(
    long DelivererUserId,
    long DeliveryRequesterUserId,
    long SenderUserId,
    long ReceiverUserId);

public sealed record DealResponse(
    long DealId,
    long InteractionContextId,
    long DelivererIntentId,
    long DeliveryRequesterIntentId,
    DealParticipants Participants,
    DealTerms Terms,
    long TermsRevision,
    long LastProposedByUserId,
    string Status,
    bool IsAgreed,
    DateTime? AgreedAtUtc,
    bool IsActive,
    bool IsFinalized,
    DateTime CreatedAtUtc,
    IReadOnlyList<string> MyRoles);

public static class DealParticipantRoles
{
    public const string Deliverer = "Deliverer";
    public const string DeliveryRequester = "DeliveryRequester";
    public const string Sender = "Sender";
    public const string Receiver = "Receiver";
}

/// <summary>
/// Погодження поточної редакції умов. expectedTermsRevision гарантує,
/// що користувач погоджує саме ту редакцію, яку бачив.
/// </summary>
[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record ConfirmDealRequest(
    [Range(typeof(long), "1", "9223372036854775807")] long ExpectedTermsRevision);

public static class DealConfirmationStatuses
{
    public const string AwaitingDeliverer = "AwaitingDeliverer";
    public const string AwaitingDeliveryRequester = "AwaitingDeliveryRequester";
    public const string Agreed = "Agreed";
    public const string Cancelled = "Cancelled";
}

/// <summary>Підтвердження однієї сторони угоди.</summary>
public sealed record PartyConfirmation(long UserId, bool Confirmed, DateTime? ConfirmedAtUtc);

public sealed record DealConfirmationResponse(
    long DealId,
    string ConfirmationStatus,
    string DealStatus,
    long TermsRevision,
    bool IsAgreed,
    DateTime? AgreedAtUtc,
    PartyConfirmation Deliverer,
    PartyConfirmation DeliveryRequester,
    long? AwaitingUserId,
    bool? AlreadyConfirmed = null);

/// <summary>
/// Коди підтвердження для відправника (pickupCode) та отримувача (deliveryCode).
/// Кожен бачить лише свій код; кур'єр кодів не отримує.
/// </summary>
public sealed record DealConfirmationCodesResponse(long DealId, string? PickupCode, string? DeliveryCode);
