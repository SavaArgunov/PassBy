using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using PassByBack.DTO.Deals;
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
    DealConfirmationService confirmations) : ControllerBase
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
}
