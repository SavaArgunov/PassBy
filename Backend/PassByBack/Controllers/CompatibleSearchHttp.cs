using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using PassByBack.Models.DelivererOrders;
using PassByBack.Services;

namespace PassByBack.Controllers;

internal static class CompatibleSearchHttp
{
    internal static async Task<IActionResult> Execute(HttpContext http, long actor, string role,
        OrderContextSearchRequest request, int page, int pageSize, long? targetId, CancellationToken ct)
    {
        http.Response.Headers.CacheControl = "no-store";
        try
        {
            var service = http.RequestServices.GetRequiredService<CompatibleOrderSearchService>();
            var result = await service.SearchAsync(actor, role, request, page, pageSize, targetId, ct);
            if (targetId.HasValue) return result.Items.Count == 0 ? new NotFoundResult() : new OkObjectResult(result.Items[0]);
            return new OkObjectResult(result);
        }
        catch (SqlException ex) when (ex.Number is 53508 or 53509) { return new NotFoundResult(); }
        catch (SqlException ex) when (ex.Number == 53507) { return new ForbidResult(); }
        catch (SearchConflictException) { return new ObjectResult(new { code = "search_changed" }) { StatusCode = 409 }; }
        catch (SearchCapacityException) { return new ObjectResult(new { code = "too_many_candidates" }) { StatusCode = 422 }; }
        catch (RoutingException ex) { return new ObjectResult(new { code = ex.Code }) { StatusCode = ex.StatusCode }; }
    }
}
