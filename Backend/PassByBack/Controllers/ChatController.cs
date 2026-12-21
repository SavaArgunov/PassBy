using System.ComponentModel.DataAnnotations;
using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.DTO.Chat;
using PassByBack.Services.Chat;

namespace PassByBack.Controllers;

/// <summary>Чат взаємодії. Доступ визначається областю видимості (див. ChatService).</summary>
[ApiController]
[Authorize]
[Route("api/interactions/{interactionContextId:long:min(1)}")]
[TypeFilter(typeof(DealExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class ChatController(ChatService chat) : ControllerBase
{
    private long UserId => long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);

    /// <summary>Склад чату, стан області видимості та право поточного користувача писати.</summary>
    [HttpGet("chat")]
    public Task<ChatInfoResponse> GetChat(long interactionContextId, CancellationToken cancellationToken) =>
        chat.GetChatAsync(UserId, interactionContextId, cancellationToken);

    [HttpPost("messages")]
    public async Task<ActionResult<ChatMessageResponse>> Send(
        long interactionContextId, SendMessageRequest request, CancellationToken cancellationToken) =>
        StatusCode(201, await chat.SendAsync(UserId, interactionContextId, request.Text, cancellationToken));

    [HttpGet("messages")]
    public Task<ChatMessagesPage> GetMessages(
        long interactionContextId,
        [FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 50,
        [FromQuery, RegularExpression("^(asc|desc)$")] string order = "asc",
        CancellationToken cancellationToken = default) =>
        chat.GetMessagesAsync(UserId, interactionContextId, page, pageSize, order == "desc", cancellationToken);

    /// <summary>Нові повідомлення після <c>afterMessageId</c> (long polling до <c>waitSeconds</c> секунд).</summary>
    [HttpGet("messages/new")]
    public Task<NewChatMessagesResponse> GetNewMessages(
        long interactionContextId,
        [FromQuery, Range(0, long.MaxValue)] long afterMessageId = 0,
        [FromQuery, Range(0, ChatService.MaxWaitSeconds)] int waitSeconds = 0,
        CancellationToken cancellationToken = default) =>
        chat.GetNewMessagesAsync(UserId, interactionContextId, afterMessageId, waitSeconds, cancellationToken);
}
