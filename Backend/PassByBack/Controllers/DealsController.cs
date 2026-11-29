using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using PassByBack.DTO.Deals;
using PassByBack.Models.Views;
using PassByBack.Services.Deals;

namespace PassByBack.Controllers;

/// <summary>Перетворює <see cref="DealException"/> на відповідь { code, message }.</summary>
public sealed class DealExceptionFilter : IExceptionFilter
{
    public void OnException(ExceptionContext context)
    {
        if (context.Exception is not DealException ex)
        {
            return;
        }

        context.Result = new ObjectResult(new { code = ex.Error.Code, message = ex.Error.Message })
        {
            StatusCode = ex.Error.Status
        };
        context.ExceptionHandled = true;
    }
}

[ApiController]
[Authorize]
[Route("api/deals")]
[TypeFilter(typeof(DealExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class DealsController(
    DealService deals,
    DealConfirmationService confirmations,
    DeliveryStageService stages,
    DeliveryCompletionService completions) : ControllerBase
{
    private long UserId =>
        long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);

    /// <summary>Угоди, у яких користувач є кур'єром, замовником, відправником чи отримувачем.</summary>
    [HttpGet]
    public Task<IReadOnlyList<DealResponse>> GetAll([FromQuery] bool? active, CancellationToken cancellationToken) =>
        deals.GetAllAsync(UserId, active, cancellationToken);

    [HttpGet("{dealId:long:min(1)}")]
    public async Task<ActionResult<DealResponse>> Get(long dealId, CancellationToken cancellationToken) =>
        await deals.GetAsync(UserId, dealId, cancellationToken)
        ?? throw new DealException(DealErrors.DealNotFound);

    /// <summary>Пропозиція умов угоди (чернетка). Автор пропозиції погоджується з нею.</summary>
    [HttpPost]
    public async Task<IActionResult> Create(CreateDealRequest request, CancellationToken cancellationToken)
    {
        var deal = await deals.CreateAsync(UserId, request, cancellationToken);
        return CreatedAtAction(nameof(Get), new { dealId = deal.DealId }, deal);
    }

    /// <summary>Нова редакція умов чернетки (контрпропозиція). Дозволена лише до погодження обома сторонами.</summary>
    [HttpPut("{dealId:long:min(1)}/terms")]
    public Task<DealResponse> UpdateTerms(
        long dealId, UpdateDealTermsRequest request, CancellationToken cancellationToken) =>
        deals.UpdateTermsAsync(UserId, dealId, request, cancellationToken);

    /// <summary>Відмова від чернетки угоди. Погоджену угоду скасувати не можна.</summary>
    [HttpPost("{dealId:long:min(1)}/cancel")]
    public Task<DealResponse> Cancel(long dealId, CancellationToken cancellationToken) =>
        deals.CancelDraftAsync(UserId, dealId, cancellationToken);

    /// <summary>Стан взаємного підтвердження: хто з двох сторін погодив поточну редакцію і коли.</summary>
    [HttpGet("{dealId:long:min(1)}/confirmation")]
    public Task<DealConfirmationResponse> GetConfirmation(long dealId, CancellationToken cancellationToken) =>
        confirmations.GetAsync(UserId, dealId, cancellationToken);

    /// <summary>
    /// Підтвердження поточної редакції умов стороною угоди. Угода стає погодженою
    /// лише після згоди обох сторін. Повторне підтвердження нічого не змінює.
    /// </summary>
    [HttpPost("{dealId:long:min(1)}/confirmation")]
    public Task<DealConfirmationResponse> Confirm(
        long dealId, ConfirmDealRequest request, CancellationToken cancellationToken) =>
        confirmations.ConfirmAsync(UserId, dealId, request, cancellationToken);

    /// <summary>Коди підтвердження передачі (для відправника) і отримання (для отримувача).</summary>
    [HttpGet("{dealId:long:min(1)}/confirmation-codes")]
    public Task<DealConfirmationCodesResponse> GetConfirmationCodes(long dealId, CancellationToken cancellationToken) =>
        confirmations.GetCodesAsync(UserId, dealId, cancellationToken);

    /// <summary>Поточний етап доставки посилки.</summary>
    [HttpGet("{dealId:long:min(1)}/stage")]
    public async Task<DeliveryStageResponse> GetStage(long dealId, CancellationToken cancellationToken)
    {
        var (deal, current) = await stages.GetCurrentAsync(UserId, dealId, cancellationToken);
        var last = current is null ? null : ToStageChange(current);
        return new DeliveryStageResponse(dealId, deal.DealExecutionStatusCode, last?.Stage, last);
    }

    /// <summary>Історія змін етапів: етап, попередній етап, час, виконавець, причина проблеми.</summary>
    [HttpGet("{dealId:long:min(1)}/stage/history")]
    public async Task<DeliveryStageHistoryResponse> GetStageHistory(long dealId, CancellationToken cancellationToken)
    {
        var history = await stages.GetHistoryAsync(UserId, dealId, cancellationToken);
        return new DeliveryStageHistoryResponse(dealId, history.Select(ToStageChange).ToList());
    }

    /// <summary>
    /// Зміна етапу учасником угоди. Сервер перевіряє права та допустимий перехід;
    /// для «Проблема» потрібна причина, для «Забрана» — код передачі від відправника.
    /// </summary>
    [HttpPost("{dealId:long:min(1)}/stage")]
    public async Task<DeliveryStageChangeResponse> ChangeStage(
        long dealId, ChangeDeliveryStageRequest request, CancellationToken cancellationToken)
    {
        var change = await stages.ChangeAsync(
            UserId, dealId, request.Stage, request.ProblemReason, request.PickupCode, cancellationToken);
        return ToStageChange(change);
    }

    /// <summary>Стан завершення доставки: підтвердження кожної сторони та час завершення.</summary>
    [HttpGet("{dealId:long:min(1)}/completion")]
    public async Task<DeliveryCompletionResponse> GetCompletion(long dealId, CancellationToken cancellationToken)
    {
        var completion = await completions.GetAsync(UserId, dealId, cancellationToken);
        var deal = await deals.GetRequiredAsync(UserId, dealId, cancellationToken);
        return ToCompletion(completion, MyCompletionParty(deal), wasRecorded: null);
    }

    /// <summary>
    /// Підтвердження вручення посилки стороною угоди. Доставка завершується лише
    /// після підтвердження обох сторін; повторне підтвердження нічого не змінює.
    /// </summary>
    [HttpPost("{dealId:long:min(1)}/completion")]
    public async Task<DeliveryCompletionResponse> ConfirmCompletion(
        long dealId, ConfirmDeliveryCompletionRequest request, CancellationToken cancellationToken)
    {
        var result = await completions.ConfirmAsync(UserId, dealId, request.DeliveryCode, cancellationToken);
        return ToCompletion(result.Completion, result.Party, result.WasRecorded);
    }

    private string? MyCompletionParty(DealResponse deal) =>
        deal.Participants.DelivererUserId == UserId ? DealParticipantRoles.Deliverer
        : deal.Participants.DeliveryRequesterUserId == UserId || deal.Participants.ReceiverUserId == UserId
            ? DealParticipantRoles.DeliveryRequester
        : null;

    private static DeliveryCompletionResponse ToCompletion(
        DealDeliveryCompletion completion, string? myParty, bool? wasRecorded) => new(
        completion.CollaborativeDealId,
        completion.CompletionStatusCode,
        completion.DealExecutionStatusCode,
        completion.IsCompleted,
        completion.CompletedAtUtc,
        new CompletionPartyConfirmation(
            completion.DelivererConfirmedAtUtc is not null,
            completion.DelivererConfirmedByUserId,
            completion.DelivererConfirmedAtUtc),
        new CompletionPartyConfirmation(
            completion.DeliveryRequesterConfirmedAtUtc is not null,
            completion.DeliveryRequesterConfirmedByUserId,
            completion.DeliveryRequesterConfirmedAtUtc),
        completion.CompletionStatusCode switch
        {
            DeliveryCompletionStatuses.AwaitingDeliverer => DealParticipantRoles.Deliverer,
            DeliveryCompletionStatuses.AwaitingDeliveryRequester => DealParticipantRoles.DeliveryRequester,
            _ => null
        },
        myParty,
        wasRecorded);

    private static DeliveryStageChangeResponse ToStageChange(DealDeliveryStageHistory change) => new(
        change.DealDeliveryStageChangeId,
        change.StageSequence,
        change.PreviousDeliveryStageCode,
        change.DeliveryStageCode,
        change.ChangedAtUtc,
        change.ChangedByUserId,
        change.ProblemReason);
}
