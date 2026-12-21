using Microsoft.AspNetCore.Mvc;
using PassByBack.Services.Routing;
using PassByBack.Services.Search;

namespace PassByBack.Controllers;

/// <summary>Спільне перетворення результатів і помилок комбінованого пошуку на HTTP-відповіді.</summary>
internal static class CompatibleSearchResult
{
    public static async Task<IActionResult> RunAsync<T>(ControllerBase controller, Func<Task<T?>> search)
        where T : class
    {
        try
        {
            var result = await search();
            return result is null
                ? controller.NotFound(new ProblemDetails
                {
                    Status = StatusCodes.Status404NotFound,
                    Title = "Order not found"
                })
                : controller.Ok(result);
        }
        catch (CompatibleSearchRejectedException ex)
        {
            return controller.Problem(ex.Message, statusCode: ex.StatusCode, title: "Search is not available");
        }
        catch (RoutingUnavailableException)
        {
            return controller.Problem(
                "The routing service is unavailable. Try again later or search with UseRoute=false.",
                statusCode: StatusCodes.Status503ServiceUnavailable,
                title: "Routing unavailable");
        }
    }
}
