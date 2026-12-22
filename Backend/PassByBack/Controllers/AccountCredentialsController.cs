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
[Route("api/users/me")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AccountCredentialsController(AccountCredentialsService service) : ControllerBase
{
    private long UserId => long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture);

    [HttpPut("email")]
    public async Task<IActionResult> ChangeEmail(ChangeEmailRequest request, CancellationToken ct) =>
        ToResponse(await service.ChangeEmailAsync(UserId, request.EmailAddress, request.CurrentPassword, ct));

    [HttpPut("password")]
    public async Task<IActionResult> ChangePassword(ChangePasswordRequest request, CancellationToken ct) =>
        ToResponse(await service.ChangePasswordAsync(UserId, request.CurrentPassword, request.NewPassword, ct));

    private IActionResult ToResponse(CredentialChangeResult result) => result switch
    {
        CredentialChangeResult.Success => NoContent(),
        CredentialChangeResult.VerificationRequired => StatusCode(403, new { message = "Valid identity verification is required." }),
        CredentialChangeResult.InvalidPassword => BadRequest(new { message = "Current password is incorrect." }),
        _ => Conflict(new { message = "The change conflicts with current account data." })
    };
}
