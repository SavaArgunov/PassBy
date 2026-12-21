using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Authorization;
using PassByBack.Models.DelivererOrders;
using PassByBack.Services;

namespace PassByBack.Controllers;

[ApiController]
[Route("api/deliverer/orders/search")]
[Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
public class DelivererOrderSearchController : ControllerBase
{
    private readonly DelivererOrderService _service;

    public DelivererOrderSearchController(
        DelivererOrderService service)
    {
        _service = service;
    }

    [HttpGet]
    public async Task<IActionResult> Search(
        [FromQuery] DelivererOrderSearchRequest filters,

        [FromQuery]
        [Range(1, 1000000)]
        int page = 1,

        [FromQuery]
        [Range(1, 100)]
        int pageSize = 20,

        CancellationToken cancellationToken = default)
    {
        var sub = User.FindFirst("sub")?.Value;

        if (!long.TryParse(sub, out var userId))
        {
            return Unauthorized();
        }

        if (filters.InitiatorOrderId is { } ownId)
        {
            var request = new OrderContextSearchRequest
            {
                InitiatorOrderId = ownId, UseWeight = filters.UseWeight ?? true, UseLength = filters.UseLength ?? true,
                UseDepth = filters.UseDepth ?? true, UseHeight = filters.UseHeight ?? true, UsePrice = filters.UsePrice ?? true
            };
            return await CompatibleSearchHttp.Execute(HttpContext, userId, "DeliveryRequester", request, page, pageSize, null, cancellationToken);
        }

        var result = await _service.SearchAsync(
            userId,
            page,
            pageSize,
            filters,
            cancellationToken);

        return Ok(result);
    }

    [HttpGet("{targetId:long:min(1)}")]
    [ProducesResponseType(typeof(CompatibleOrder), 200)]
    public async Task<IActionResult> Details(long targetId, [FromQuery] OrderContextSearchRequest request, CancellationToken cancellationToken)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var userId)) return Unauthorized();
        return await CompatibleSearchHttp.Execute(HttpContext, userId, "DeliveryRequester", request, 1, 1, targetId, cancellationToken);
    }
}
