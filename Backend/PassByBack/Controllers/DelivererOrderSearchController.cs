using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Authorization;
using PassByBack.Models.DelivererOrders;
using PassByBack.Services;
using PassByBack.Services.Routing;
using PassByBack.Services.Search;

namespace PassByBack.Controllers;

[ApiController]
[Route("api/deliverer/orders/search")]
[Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
public class DelivererOrderSearchController : ControllerBase
{
    private readonly DelivererOrderService _service;
    private readonly CompatibleOrderSearchService _compatibleSearch;

    public DelivererOrderSearchController(
        DelivererOrderService service,
        CompatibleOrderSearchService compatibleSearch)
    {
        _service = service;
        _compatibleSearch = compatibleSearch;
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

        if (filters.RequesterOrderId is not null)
        {
            return await CompatibleSearchResult.RunAsync(this, async () =>
                await _compatibleSearch.SearchDelivererOrdersAsync(
                    userId, filters, page, pageSize, cancellationToken));
        }

        var result = await _service.SearchAsync(
            userId,
            page,
            pageSize,
            filters,
            cancellationToken);

        return Ok(result);
    }
}
