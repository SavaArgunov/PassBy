using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Chat;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using PassByBack.Services.Deals;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Chat;

public static class ChatErrors
{
    public static readonly DealError NotMember = new(403, "not_chat_member", "Ви не маєте доступу до чату цієї взаємодії.");
    public static readonly DealError Archived = new(409, "chat_archived", "Взаємодію архівовано: надсилати повідомлення не можна.");
    public static readonly DealError LimitReached = new(409, "chat_limit_reached", "Досягнуто ліміту повідомлень цього чату.");
    public static readonly DealError SendNotAllowed = new(403, "chat_send_not_allowed", "Політика чату не дозволяє надсилати повідомлення.");
    public static readonly DealError InvalidText = new(400, "invalid_message", "Текст повідомлення не може бути порожнім або довшим за 4000 символів.");

    public static DealError? FromSqlNumber(int number) => number switch
    {
        51040 => InvalidText,
        51041 => DealErrors.InteractionNotFound,
        51042 => NotMember,
        51043 => SendNotAllowed,
        51044 => LimitReached,
        51045 => Archived,
        _ => null
    };
}

/// <summary>Область видимості чату: учасники та стан, що визначає їх склад.</summary>
internal sealed record ChatScope(
    InteractionContextDetails Context,
    long? AgreedDealId,
    IReadOnlyDictionary<long, IReadOnlyList<string>> Members)
{
    public string Name => AgreedDealId is null ? ChatScopes.BeforeAgreement : ChatScopes.Agreed;

    public IReadOnlyList<string> RolesOf(long userId) =>
        Members.TryGetValue(userId, out var roles) ? roles : [];

    public bool IsMember(long userId) => Members.ContainsKey(userId);

    /// <summary>Причина, з якої користувач не може писати; null — може.</summary>
    public string? CannotSendReason(long userId)
    {
        if (!IsMember(userId)) return "not_member";
        if (Context.IsArchived == true) return "archived";
        if (Context.MaxNumberMessages is { } max && (Context.MessageCount ?? 0) >= max) return "limit_reached";
        return Context.CanSendMessage == true ? null : "not_allowed";
    }
}

public static class ChatScopes
{
    public const string BeforeAgreement = "BeforeAgreement";
    public const string Agreed = "Agreed";
}

public sealed class ChatService(AppDbContext db)
{
    public const int MaxWaitSeconds = 30;
    private const int PollIntervalMilliseconds = 1000;
    private const int NewMessagesLimit = 100;

    /// <summary>
    /// Визначає склад чату за станом взаємодії: до погодження угоди — кур'єр і замовник;
    /// після — кур'єр, відправник і отримувач останньої погодженої угоди (замовник є одним із них).
    /// Збігається з перевіркою в dbo.SendUserMessage.
    /// </summary>
    internal async Task<ChatScope> GetScopeAsync(long interactionContextId, CancellationToken ct)
    {
        var context = await db.InteractionContextDetails.AsNoTracking()
            .FirstOrDefaultAsync(x => x.InteractionContextId == interactionContextId, ct)
            ?? throw new DealException(DealErrors.InteractionNotFound);

        var delivererUserId = await db.DelivererIntentDetails.AsNoTracking()
            .Where(x => x.DelivererIntentId == context.DelivererIntentId)
            .Select(x => x.AuthorDelivererUserId).FirstAsync(ct);
        var requesterUserId = await db.DeliveryRequesterIntentDetails.AsNoTracking()
            .Where(x => x.DeliveryRequesterIntentId == context.DeliveryRequesterIntentId)
            .Select(x => x.AuthorDeliveryRequesterUserId).FirstAsync(ct);

        var agreedDealId = await db.CollaborativeDealDetails.AsNoTracking()
            .Where(x => x.InteractionContextId == interactionContextId && x.AgreedAtUtc != null)
            .OrderByDescending(x => x.CreatedAtUtc).ThenByDescending(x => x.NegotiationId)
            .Select(x => (long?)x.NegotiationId).FirstOrDefaultAsync(ct);

        var roles = new Dictionary<long, List<string>>
        {
            [delivererUserId] = [DealParticipantRoles.Deliverer]
        };
        void Add(long userId, string role)
        {
            if (!roles.TryGetValue(userId, out var list)) roles[userId] = list = [];
            if (!list.Contains(role)) list.Add(role);
        }
        Add(requesterUserId, DealParticipantRoles.DeliveryRequester);

        if (agreedDealId is not null)
        {
            var delivery = await db.InteractionParticipantDetails.AsNoTracking()
                .Where(x => x.InteractionContextId == interactionContextId && x.NegotiationId == agreedDealId &&
                            x.UserId != null && x.ParticipantStatusCode == "Active" &&
                            (x.ParticipantRoleCode == DealParticipantRoles.Sender ||
                             x.ParticipantRoleCode == DealParticipantRoles.Receiver))
                .Select(x => new { UserId = x.UserId!.Value, Role = x.ParticipantRoleCode! })
                .ToListAsync(ct);
            foreach (var row in delivery) Add(row.UserId, row.Role);
        }

        return new ChatScope(context, agreedDealId,
            roles.ToDictionary(x => x.Key, x => (IReadOnlyList<string>)x.Value));
    }

    private async Task<ChatScope> RequireMemberAsync(long userId, long interactionContextId, CancellationToken ct)
    {
        var scope = await GetScopeAsync(interactionContextId, ct);
        return scope.IsMember(userId) ? scope : throw new DealException(ChatErrors.NotMember);
    }

    public async Task<ChatInfoResponse> GetChatAsync(long userId, long interactionContextId, CancellationToken ct)
    {
        var scope = await RequireMemberAsync(userId, interactionContextId, ct);
        var reason = scope.CannotSendReason(userId);
        return new ChatInfoResponse(
            interactionContextId, scope.Context.InteractionStatusCode, scope.Name, scope.AgreedDealId,
            scope.Members.Select(x => new ChatMemberResponse(x.Key, x.Value)).OrderBy(x => x.UserId).ToList(),
            scope.RolesOf(userId), reason is null, reason,
            scope.Context.MessageCount ?? 0, scope.Context.MaxNumberMessages, scope.Context.IsArchived == true);
    }

    public async Task<ChatMessageResponse> SendAsync(
        long userId, long interactionContextId, string? text, CancellationToken ct)
    {
        var trimmed = text?.Trim();
        if (string.IsNullOrEmpty(trimmed) || trimmed.Length > 4000)
            throw new DealException(ChatErrors.InvalidText);

        var scope = await RequireMemberAsync(userId, interactionContextId, ct);
        switch (scope.CannotSendReason(userId))
        {
            case null: break;
            case "archived": throw new DealException(ChatErrors.Archived);
            case "limit_reached": throw new DealException(ChatErrors.LimitReached);
            default: throw new DealException(ChatErrors.SendNotAllowed);
        }

        long messageId;
        try
        {
            messageId = await db.ExecuteProcedureAsync(
                "dbo.SendUserMessage",
                [
                    BigIntParameter("@InteractionContextId", interactionContextId),
                    BigIntParameter("@AuthorUserId", userId),
                    NVarCharParameter("@MessageText", trimmed, -1)
                ],
                reader => reader.GetInt64(reader.GetOrdinal("userMessageId")), ct);
        }
        catch (SqlException ex) when (ChatErrors.FromSqlNumber(ex.Number) is not null)
        {
            throw new DealException(ChatErrors.FromSqlNumber(ex.Number)!);
        }

        var row = await db.UserMessages.AsNoTracking().FirstAsync(x => x.UserMessageId == messageId, ct);
        return ToResponse(row, scope, userId);
    }

    /// <summary>Сторінка історії у хронологічному порядку (asc — від найстарішого, desc — від найновішого).</summary>
    public async Task<ChatMessagesPage> GetMessagesAsync(
        long userId, long interactionContextId, int page, int pageSize, bool newestFirst, CancellationToken ct)
    {
        var scope = await RequireMemberAsync(userId, interactionContextId, ct);
        var query = db.UserMessages.AsNoTracking().Where(x => x.InteractionContextId == interactionContextId);
        var total = await query.LongCountAsync(ct);

        var ordered = newestFirst
            ? query.OrderByDescending(x => x.SentAtUtc).ThenByDescending(x => x.UserMessageId)
            : query.OrderBy(x => x.SentAtUtc).ThenBy(x => x.UserMessageId);
        var rows = await ordered.Skip((page - 1) * pageSize).Take(pageSize).ToListAsync(ct);

        return new ChatMessagesPage(
            rows.Select(x => ToResponse(x, scope, userId)).ToList(), page, pageSize, total,
            (long)page * pageSize < total, newestFirst ? "desc" : "asc");
    }

    /// <summary>
    /// Нові повідомлення з id більшим за <paramref name="afterMessageId"/>. Якщо їх немає, чекає
    /// до <paramref name="waitSeconds"/> секунд (long polling), не завантажуючи всю переписку.
    /// </summary>
    public async Task<NewChatMessagesResponse> GetNewMessagesAsync(
        long userId, long interactionContextId, long afterMessageId, int waitSeconds, CancellationToken ct)
    {
        var scope = await RequireMemberAsync(userId, interactionContextId, ct);
        var deadline = DateTime.UtcNow.AddSeconds(Math.Clamp(waitSeconds, 0, MaxWaitSeconds));

        while (true)
        {
            var rows = await db.UserMessages.AsNoTracking()
                .Where(x => x.InteractionContextId == interactionContextId && x.UserMessageId > afterMessageId)
                .OrderBy(x => x.UserMessageId).Take(NewMessagesLimit).ToListAsync(ct);

            if (rows.Count > 0 || DateTime.UtcNow >= deadline)
            {
                // Склад чату міг змінитися за час очікування: актуалізуємо доступ перед видачею.
                scope = await RequireMemberAsync(userId, interactionContextId, ct);
                return new NewChatMessagesResponse(
                    rows.Select(x => ToResponse(x, scope, userId)).ToList(),
                    rows.Count > 0 ? rows[^1].UserMessageId : afterMessageId,
                    scope.CannotSendReason(userId) is null);
            }

            await Task.Delay(PollIntervalMilliseconds, ct);
        }
    }

    private static ChatMessageResponse ToResponse(UserMessageRow row, ChatScope scope, long userId) => new(
        row.UserMessageId, row.InteractionContextId, row.AuthorUserId, scope.RolesOf(row.AuthorUserId),
        row.UserMessageText, row.SentAtUtc, row.AuthorUserId == userId);
}
