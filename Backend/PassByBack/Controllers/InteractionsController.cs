using System.Globalization;
using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Data.SqlClient;
using PassByBack.Authorization;
using PassByBack.DTO.Interactions;
using PassByBack.Services;

namespace PassByBack.Controllers;

public sealed class InteractionExceptionFilter : IExceptionFilter
{
    public void OnException(ExceptionContext context)
    {
        if (context.Exception is not SqlException ex) return;
        var (status, code) = MapSqlError(ex.Number);
        context.Result = new ObjectResult(new { code, message = status == 409 ? "The interaction or orders are not available in their current state." : status == 400 ? "Invalid interaction request." : "The interaction request could not be completed." }) { StatusCode = status };
        context.ExceptionHandled = true;
    }

    public static (int Status, string Code) MapSqlError(int number) => number switch
    {
        51020 or 51021 or 51035 or 51040 or 51042 => (400, "invalid_interaction"),
        51023 or 51024 or 51025 or 51026 or 51028 or 51029 or 51032 or 51033 or 51041 or 51043 or 2601 or 2627 => (409, "interaction_conflict"),
        51030 or 51031 or 1205 => (409, "interaction_busy"),
        _ => (500, "interaction_error")
    };
}

[ApiController]
[Authorize(Roles = AppRoles.Deliverer + "," + AppRoles.DeliveryRequester)]
[Route("api/interactions")]
[TypeFilter(typeof(InteractionExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class InteractionsController(IInteractionService interactions) : ControllerBase
{
    private long Actor => long.Parse(User.FindFirst("sub")!.Value, CultureInfo.InvariantCulture);

    [HttpPost]
    [ProducesResponseType(typeof(InteractionResponse), 201)] [ProducesResponseType(400)] [ProducesResponseType(403)] [ProducesResponseType(409)]
    public async Task<IActionResult> Create(CreateInteractionRequest request, CancellationToken ct)
    {
        if (!AppRoles.TryNormalize(request.RequestInitiatorCode, out var role)) return BadRequest(new { code = "invalid_role" });
        if (!User.IsInRole(role)) return Forbid();
        var result = await interactions.CreateAsync(Actor, role, request.InitiatorOrderId, request.TargetOrderId, ct);
        return result is null ? Conflict(new { code = "orders_unavailable" }) : CreatedAtAction(nameof(Get), new { interactionId = result.InteractionContextId }, result);
    }

    [HttpGet]
    [ProducesResponseType(typeof(InteractionPage), 200)] [ProducesResponseType(400)]
    public async Task<IActionResult> List([FromQuery, Required] string? direction,
        [FromQuery, Range(1, 1000000)] int page = 1, [FromQuery, Range(1, 100)] int pageSize = 20,
        CancellationToken ct = default)
    {
        if (!string.Equals(direction, "incoming", StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(direction, "outgoing", StringComparison.OrdinalIgnoreCase)) return BadRequest(new { code = "invalid_direction" });
        return Ok(await interactions.ListPendingAsync(Actor, User.IsInRole(AppRoles.Deliverer), User.IsInRole(AppRoles.DeliveryRequester),
            string.Equals(direction, "incoming", StringComparison.OrdinalIgnoreCase), page, pageSize, ct));
    }

    [HttpGet("{interactionId:long:min(1)}")]
    [ProducesResponseType(typeof(InteractionResponse), 200)] [ProducesResponseType(404)]
    public async Task<IActionResult> Get(long interactionId, CancellationToken ct)
    {
        var current = await interactions.GetAsync(Actor, interactionId, ct);
        return current is null || !User.IsInRole(current.ActorRole) ? NotFound() : Ok(current.Interaction);
    }

    [HttpPost("{interactionId:long:min(1)}/accept")]
    [ProducesResponseType(typeof(InteractionResponse), 200)] [ProducesResponseType(403)] [ProducesResponseType(404)] [ProducesResponseType(409)]
    public Task<IActionResult> Accept(long interactionId, CancellationToken ct) => Respond(interactionId, true, ct);

    [HttpPost("{interactionId:long:min(1)}/reject")]
    [ProducesResponseType(typeof(InteractionResponse), 200)] [ProducesResponseType(403)] [ProducesResponseType(404)] [ProducesResponseType(409)]
    public Task<IActionResult> Reject(long interactionId, CancellationToken ct) => Respond(interactionId, false, ct);

    private async Task<IActionResult> Respond(long interactionId, bool accept, CancellationToken ct)
    {
        var current = await interactions.GetAsync(Actor, interactionId, ct);
        if (current is null || !User.IsInRole(current.ActorRole)) return NotFound();
        if (current.Interaction.RequestInitiatorCode is not (AppRoles.Deliverer or AppRoles.DeliveryRequester)) return Conflict(new { code = "interaction_conflict" });
        if (current.ActorRole == current.Interaction.RequestInitiatorCode) return Forbid();
        if (current.Interaction.InteractionStatusCode != "Unilateral") return Conflict(new { code = "interaction_conflict" });
        return Ok(await interactions.RespondAsync(Actor, current, accept, ct));
    }
}
