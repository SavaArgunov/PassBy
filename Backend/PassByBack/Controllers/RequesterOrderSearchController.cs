using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using PassByBack.Authorization;
using PassByBack.Models.Search;
using PassByBack.Services.Search;

namespace PassByBack.Controllers;

/// <summary>Пошук кур'єром замовлень замовників за обраним власним замовленням.</summary>
[ApiController]
[Route("api/requester/orders/search")]
[Authorize(Policy = AppPolicies.RequireDeliverer)]
public class RequesterOrderSearchController(CompatibleOrderSearchService service) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> Search(
        [FromQuery] RequesterOrderSearchRequest request,

        [FromQuery]
        [Range(1, 1000000)]
        int page = 1,

        [FromQuery]
        [Range(1, 100)]
        int pageSize = 20,

        CancellationToken cancellationToken = default)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var userId))
        {
            return Unauthorized();
        }

        return await CompatibleSearchResult.RunAsync(this, async () =>
            await service.SearchRequesterOrdersAsync(userId, request, page, pageSize, cancellationToken));
    }
}
