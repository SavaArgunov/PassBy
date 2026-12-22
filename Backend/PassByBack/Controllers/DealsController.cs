using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using PassByBack.DTO.Deals;
using PassByBack.Services.Deals;

namespace PassByBack.Controllers;

/// <summary>Перетворює DealException на відповідь { code, message }.</summary>
public sealed class DealExceptionFilter : IExceptionFilter
{
    public void OnException(ExceptionContext context)
    {
        if (context.Exception is not DealException ex) return;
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
public sealed class DealsController(DealService deals, DealConfirmationService confirmations,
    DeliveryStageService stages, DeliveryCompletionService completions) : ControllerBase
{
    private long UserId => long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);

    [HttpGet]
    public Task<IReadOnlyList<DealResponse>> GetAll([FromQuery] bool? active, CancellationToken cancellationToken) =>
        deals.GetAllAsync(UserId, active, cancellationToken);

    [HttpGet("{dealId:long:min(1)}")]
    public async Task<ActionResult<DealResponse>> Get(long dealId, CancellationToken cancellationToken) =>
        await deals.GetAsync(UserId, dealId, cancellationToken) ?? throw new DealException(DealErrors.DealNotFound);

    /// <summary>Початок переговорів у Mutual-взаємодії.</summary>
    [HttpPost]
    public async Task<IActionResult> Create(CreateDealRequest request, CancellationToken cancellationToken)
    {
        var deal = await deals.CreateAsync(UserId, request, cancellationToken);
        return CreatedAtAction(nameof(Get), new { dealId = deal.DealId }, deal);
    }

    [HttpPut("{dealId:long:min(1)}/terms")]
    public Task<DealResponse> UpdateTerms(long dealId, UpdateDealTermsRequest request, CancellationToken cancellationToken) =>
        deals.UpdateTermsAsync(UserId, dealId, request, cancellationToken);

    /// <summary>Скасування угоди до передачі посилки, якщо фінансовий стан дозволяє.</summary>
    [HttpPost("{dealId:long:min(1)}/cancel")]
    public Task<DealResponse> Cancel(long dealId, CancellationToken cancellationToken) =>
        deals.CancelAsync(UserId, dealId, cancellationToken);

    /// <summary>Створення учасника доставки замовником для використання в редакції умов.</summary>
    [HttpPost("interactions/{interactionContextId:long:min(1)}/participants")]
    [ProducesResponseType(typeof(CreateDealParticipantResponse), 201)]
    [ProducesResponseType(400), ProducesResponseType(403), ProducesResponseType(404), ProducesResponseType(409), ProducesResponseType(503)]
    public async Task<ActionResult<CreateDealParticipantResponse>> CreateParticipant(long interactionContextId,
        CreateDealParticipantRequest request, CancellationToken cancellationToken) =>
        StatusCode(201, await deals.CreateParticipantAsync(UserId, interactionContextId, request, cancellationToken));

    /// <summary>Стан підтвердження участі відправника й отримувача угоди.</summary>
    [HttpGet("{dealId:long:min(1)}/participants")]
    public Task<DealParticipantsResponse> GetParticipants(long dealId, CancellationToken cancellationToken) =>
        deals.GetParticipantsAsync(UserId, dealId, cancellationToken);

    /// <summary>Стан підтвердження телефонного запрошення замовника.</summary>
    [HttpGet("phone-participants/{phoneParticipantId:long:min(1)}")]
    public Task<PhoneParticipantStatusResponse> GetPhoneParticipant(long phoneParticipantId,
        CancellationToken cancellationToken) =>
        deals.GetPhoneParticipantAsync(UserId, phoneParticipantId, cancellationToken);

    [HttpPost("{dealId:long:min(1)}/payment-method")]
    public Task<DealResponse> SelectPaymentMethod(long dealId, SelectDealPaymentMethodRequest request,
        CancellationToken cancellationToken) => deals.SelectPaymentMethodAsync(UserId, dealId, request.PaymentMethodId, cancellationToken);

    [HttpGet("{dealId:long:min(1)}/confirmation")]
    public Task<DealConfirmationResponse> GetConfirmation(long dealId, CancellationToken cancellationToken) =>
        confirmations.GetAsync(UserId, dealId, cancellationToken);

    [HttpPost("{dealId:long:min(1)}/confirmation")]
    [ProducesResponseType(typeof(DealConfirmationResponse), 200)]
    [ProducesResponseType(400), ProducesResponseType(403), ProducesResponseType(404), ProducesResponseType(409)]
    public Task<DealConfirmationResponse> Confirm(long dealId, ConfirmDealRequest request, CancellationToken cancellationToken) =>
        confirmations.ConfirmAsync(UserId, dealId, request, cancellationToken);

    /// <summary>Код для QR учасника: відправник отримує код передачі, отримувач — код вручення.</summary>
    [HttpGet("{dealId:long:min(1)}/confirmation-codes")]
    [ProducesResponseType(typeof(DealCodeResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status409Conflict)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public Task<DealCodeResponse> GetConfirmationCodes(long dealId, CancellationToken cancellationToken) =>
        confirmations.GetCodeAsync(UserId, dealId, cancellationToken);

    [HttpGet("{dealId:long:min(1)}/stage")]
    public async Task<DeliveryStageResponse> GetStage(long dealId, CancellationToken cancellationToken)
    {
        var deal = await stages.GetAsync(UserId, dealId, cancellationToken);
        var last = DeliveryStageService.History(deal).LastOrDefault();
        return new DeliveryStageResponse(dealId, deal.DealExecutionStatusCode, last?.Stage, last);
    }

    [HttpGet("{dealId:long:min(1)}/stage/history")]
    public async Task<DeliveryStageHistoryResponse> GetStageHistory(long dealId, CancellationToken cancellationToken) =>
        new(dealId, DeliveryStageService.History(await stages.GetAsync(UserId, dealId, cancellationToken)));

    [HttpPost("{dealId:long:min(1)}/stage")]
    public Task<DeliveryStageChangeResponse> ChangeStage(long dealId, ChangeDeliveryStageRequest request,
        CancellationToken cancellationToken) => stages.ChangeAsync(UserId, dealId, request.Stage, request.PickupCode, cancellationToken);

    [HttpGet("{dealId:long:min(1)}/completion")]
    public Task<DeliveryCompletionResponse> GetCompletion(long dealId, CancellationToken cancellationToken) =>
        completions.GetAsync(UserId, dealId, cancellationToken);

    [HttpPost("{dealId:long:min(1)}/completion")]
    public Task<DeliveryCompletionResponse> ConfirmCompletion(long dealId, ConfirmDeliveryCompletionRequest request,
        CancellationToken cancellationToken) => completions.ConfirmAsync(UserId, dealId, request.DeliveryCode, cancellationToken);
}
