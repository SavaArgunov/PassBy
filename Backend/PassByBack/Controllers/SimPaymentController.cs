using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Services.Deals;

namespace PassByBack.Controllers;

[ApiController]
[Authorize]
[Route("api/deals/{dealId:long:min(1)}/sim-payment")]
[TypeFilter(typeof(DealExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class SimPaymentController(SimPaymentService payments) : ControllerBase
{
    [HttpPost("{operation}")]
    public Task<SimPaymentResponse> Execute(long dealId, string operation, CancellationToken ct) =>
        payments.ExecuteAsync(long.Parse(User.FindFirstValue(JwtRegisteredClaimNames.Sub)!, CultureInfo.InvariantCulture),
            dealId, operation, ct);
}
