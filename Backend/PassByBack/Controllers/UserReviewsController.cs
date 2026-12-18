using System.ComponentModel.DataAnnotations;
using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Authorization;
using PassByBack.DTO.Users;
using PassByBack.Services;

namespace PassByBack.Controllers;

[ApiController]
[Authorize(Roles = AppRoles.Deliverer + "," + AppRoles.DeliveryRequester)]
[Route("api/users")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class UserReviewsController(UserReviewsService reviews) : ControllerBase
{
    [HttpGet("{userId:long:min(1)}/reviews")]
    [ProducesResponseType(typeof(UserReviewsResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status401Unauthorized)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<UserReviewsResponse>> Get(long userId,
        [FromQuery, Required] string? role,
        [FromQuery, Range(1, 1000000)] int page = 1,
        [FromQuery, Range(1, 100)] int pageSize = 20,
        [FromQuery] string sortBy = "dateDesc",
        CancellationToken cancellationToken = default)
    {
        if (!AppRoles.TryNormalize(role, out var roleCode))
            return BadRequest(new { message = "Unknown role", available = AppRoles.All });

        if (sortBy is not ("dateDesc" or "dateAsc"))
            return BadRequest(new { message = "Unknown sort order", available = new[] { "dateDesc", "dateAsc" } });

        var actorUserId = long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);
        var result = await reviews.GetAsync(actorUserId, userId, roleCode, page, pageSize,
            sortBy == "dateAsc", cancellationToken);
        return result is null ? NotFound() : Ok(result);
    }
}
