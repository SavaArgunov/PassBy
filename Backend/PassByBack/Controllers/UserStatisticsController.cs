using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.DTO.Users;
using PassByBack.Services;

namespace PassByBack.Controllers;

[ApiController]
[Authorize]
[Route("api/statistics")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class UserStatisticsController(UserStatisticsService statistics) : ControllerBase
{
    [HttpGet("me")]
    [ProducesResponseType(typeof(UserStatisticsResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status401Unauthorized)]
    [ProducesResponseType(StatusCodes.Status500InternalServerError)]
    public Task<UserStatisticsResponse> Get(CancellationToken cancellationToken) =>
        statistics.GetAsync(long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!,
            CultureInfo.InvariantCulture), cancellationToken);

    [HttpGet("me/geography")]
    [ProducesResponseType(typeof(UserGeographicStatisticsResponse), StatusCodes.Status200OK)]
    [ProducesResponseType(StatusCodes.Status401Unauthorized)]
    [ProducesResponseType(StatusCodes.Status500InternalServerError)]
    public Task<UserGeographicStatisticsResponse> GetGeography(CancellationToken cancellationToken) =>
        statistics.GetGeographyAsync(long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!,
            CultureInfo.InvariantCulture), cancellationToken);
}
