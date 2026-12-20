using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Data.SqlClient;
using Microsoft.AspNetCore.RateLimiting;
using PassByBack.Authorization;
using PassByBack.DTO.Users;
using PassByBack.Services;

namespace PassByBack.Controllers;

public sealed class TrustedConnectionExceptionFilter : IExceptionFilter
{
    public void OnException(ExceptionContext context)
    {
        if (context.Exception is TrustedRequestProcessedException)
        {
            context.Result = new ObjectResult(new { message = "Request conflicts with its current state." }) { StatusCode = 409 };
            context.ExceptionHandled = true;
            return;
        }
        if (context.Exception is not SqlException ex) return;
        if (ex.Number == 52821)
        {
            context.Result = new ObjectResult(new { message = "The connection is used by an active agreed deal." }) { StatusCode = 409 };
            context.ExceptionHandled = true;
            return;
        }
        var status = ex.Number switch
        {
            52706 or 52804 or 52808 or 52816 => 400,
            52707 or 52806 or 52812 or 52819 or 52826 => 403,
            52809 or 52810 or 52811 or 52817 or 52818 => 404,
            52807 or 52813 or 52814 or 52815 or 52820 or 52822 => 409,
            _ => 500
        };
        context.Result = new ObjectResult(new { message = status switch { 400 => "Invalid request.", 403 => "Account is unavailable or not eligible.", 404 => "Request not found.", 409 => "Request conflicts with its current state.", _ => "The request could not be completed." } }) { StatusCode = status };
        context.ExceptionHandled = true;
    }
}

[ApiController]
[Authorize]
[Route("api/trusted-connections")]
[TypeFilter(typeof(TrustedConnectionExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class TrustedConnectionsController(TrustedConnectionsService service) : ControllerBase
{
    private long Actor => long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);

    [HttpPost("requests")]
    [EndpointSummary("Send a trusted connection request")]
    [ProducesResponseType(typeof(TrustedRequest), 201)]
    [ProducesResponseType(400)] [ProducesResponseType(403)] [ProducesResponseType(409)]
    public async Task<IActionResult> Create(CreateTrustedRequest request, CancellationToken ct) =>
        StatusCode(201, await service.CreateAsync(Actor, request.ReceiverUserId, ct));

    [HttpGet("requests")]
    [EndpointSummary("List incoming or outgoing pending requests")]
    [EndpointDescription("Direction must be incoming or outgoing. The current user is taken from the access token.")]
    [ProducesResponseType(typeof(IReadOnlyList<TrustedRequest>), 200)]
    public async Task<IActionResult> Requests([FromQuery] string direction, CancellationToken ct)
    {
        if (!string.Equals(direction, "incoming", StringComparison.OrdinalIgnoreCase) && !string.Equals(direction, "outgoing", StringComparison.OrdinalIgnoreCase))
            return BadRequest(new { message = "Direction must be incoming or outgoing." });
        var actor = Actor;
        var incoming = string.Equals(direction, "incoming", StringComparison.OrdinalIgnoreCase);
        var rows = await service.ListAsync(actor, "Pending", ct);
        return Ok(rows.Where(x => incoming ? x.ReceiverUserId == actor : x.InitiatorUserId == actor));
    }

    [HttpPost("requests/{requestId:long:min(1)}/accept")]
    [EndpointSummary("Accept a received request")]
    [ProducesResponseType(typeof(TrustedRequest), 200)] [ProducesResponseType(404)] [ProducesResponseType(409)]
    public Task<IActionResult> Accept(long requestId, CancellationToken ct) => Respond(requestId, true, ct);

    [HttpPost("requests/{requestId:long:min(1)}/reject")]
    [EndpointSummary("Reject a received request")]
    [ProducesResponseType(typeof(TrustedRequest), 200)] [ProducesResponseType(404)] [ProducesResponseType(409)]
    public Task<IActionResult> Reject(long requestId, CancellationToken ct) => Respond(requestId, false, ct);

    private async Task<IActionResult> Respond(long id, bool accept, CancellationToken ct)
    {
        var result = await service.RespondAsync(Actor, id, accept, ct);
        return result is null ? NotFound() : Ok(result);
    }

    [HttpGet]
    [EndpointSummary("List active trusted persons and available public profile roles")]
    [ProducesResponseType(typeof(IReadOnlyList<TrustedPerson>), 200)]
    public Task<IReadOnlyList<TrustedPerson>> People(CancellationToken ct) => service.PeopleAsync(Actor, ct);

    [HttpPost("{connectionId:long:min(1)}/terminate")]
    [EndpointSummary("Terminate an active trusted connection")]
    [ProducesResponseType(typeof(TrustedRequest), 200)] [ProducesResponseType(404)] [ProducesResponseType(409)]
    public Task<TrustedRequest> Terminate(long connectionId, CancellationToken ct) => service.TerminateAsync(Actor, connectionId, ct);

    [HttpPost("search")]
    [Authorize(Roles = AppRoles.Deliverer + "," + AppRoles.DeliveryRequester)]
    [EnableRateLimiting(PhoneSearchRateLimit.Policy)]
    [EndpointSummary("Find a user by an exact confirmed phone number")]
    [ProducesResponseType(typeof(TrustedUserSearchResult), 200)] [ProducesResponseType(400)] [ProducesResponseType(404)] [ProducesResponseType(429)]
    public async Task<IActionResult> Search(SearchTrustedUserRequest request, CancellationToken ct)
    {
        var result = await service.SearchByPhoneAsync(Actor, request.PhoneNumber, ct);
        return result is null ? NotFound() : Ok(result);
    }
}
