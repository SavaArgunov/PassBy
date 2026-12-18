using System.ComponentModel.DataAnnotations;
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
public sealed class UserPublicProfileController(UserPublicProfileService profiles) : ControllerBase
{
    [HttpGet("{userId:long:min(1)}/public-profile")]
    [ProducesResponseType(typeof(UserPublicProfileResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status400BadRequest)]
    [ProducesResponseType(StatusCodes.Status401Unauthorized)]
    [ProducesResponseType(StatusCodes.Status403Forbidden)]
    [ProducesResponseType(StatusCodes.Status404NotFound)]
    public async Task<ActionResult<UserPublicProfileResponse>> Get(long userId,
        [FromQuery, Required] string? role, CancellationToken cancellationToken)
    {
        if (!AppRoles.TryNormalize(role, out var roleCode))
            return BadRequest(new { message = "Unknown role", available = AppRoles.All });

        var profile = await profiles.GetAsync(userId, roleCode, cancellationToken);
        return profile is null ? NotFound() : Ok(profile);
    }
}
