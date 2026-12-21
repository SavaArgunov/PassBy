using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Authorization;
using PassByBack.Models.DelivererOrders;
using PassByBack.Services;

namespace PassByBack.Controllers;

[ApiController]
[Authorize(Policy = AppPolicies.RequireDeliverer)]
[Route("api/requester/orders/search")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class RequesterOrderSearchController : ControllerBase
{
    [HttpGet]
    [ProducesResponseType(typeof(CompatibleOrderPage), 200)]
    public async Task<IActionResult> Search([FromQuery] OrderContextSearchRequest request,
        [FromQuery, Range(1, 1000000)] int page = 1, [FromQuery, Range(1, 100)] int pageSize = 20,
        CancellationToken cancellationToken = default)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actor)) return Unauthorized();
        return await CompatibleSearchHttp.Execute(HttpContext, actor, "Deliverer", request, page, pageSize, null, cancellationToken);
    }

    [HttpGet("{targetId:long:min(1)}")]
    [ProducesResponseType(typeof(CompatibleOrder), 200)]
    public async Task<IActionResult> Details(long targetId, [FromQuery] OrderContextSearchRequest request, CancellationToken cancellationToken)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actor)) return Unauthorized();
        return await CompatibleSearchHttp.Execute(HttpContext, actor, "Deliverer", request, 1, 1, targetId, cancellationToken);
    }
}
