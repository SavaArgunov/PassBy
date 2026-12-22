using System.ComponentModel.DataAnnotations;
using System.Text.Json.Serialization;

namespace PassByBack.DTO.Chat;

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed record SendMessageRequest([Required, StringLength(4000, MinimumLength = 1)] string Text);

public sealed record ChatMemberResponse(long UserId, IReadOnlyList<string> Roles);

/// <summary>Область видимості чату та право поточного користувача писати в нього.</summary>
/// <param name="Scope">BeforeAgreement — кур'єр і замовник; Agreed — кур'єр, відправник і отримувач погодженої угоди.</param>
public sealed record ChatInfoResponse(
    long InteractionContextId,
    string InteractionStatus,
    string Scope,
    long? AgreedDealId,
    IReadOnlyList<ChatMemberResponse> Members,
    IReadOnlyList<string> MyRoles,
    bool CanSend,
    string? CannotSendReason,
    long MessageCount,
    int? MaxNumberMessages,
    bool IsArchived);

public sealed record ChatMessageResponse(
    long MessageId,
    long InteractionContextId,
    long AuthorUserId,
    IReadOnlyList<string> AuthorRoles,
    string Text,
    DateTime SentAtUtc,
    bool IsMine);

public sealed record ChatMessagesPage(
    IReadOnlyList<ChatMessageResponse> Items,
    int Page,
    int PageSize,
    long TotalCount,
    bool HasMore,
    string Order);

/// <summary>Нові повідомлення після <c>afterMessageId</c>; <c>LastMessageId</c> передається в наступний запит.</summary>
public sealed record NewChatMessagesResponse(
    IReadOnlyList<ChatMessageResponse> Items,
    long LastMessageId,
    bool CanSend);
