using Microsoft.OpenApi.Models;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace PassByBack.Controllers;

public sealed class InteractionOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (context.MethodInfo.DeclaringType != typeof(InteractionsController)) return;
        operation.Summary = context.MethodInfo.Name switch
        {
            nameof(InteractionsController.Create) => "Create an interaction between two orders",
            nameof(InteractionsController.Get) => "Read the current interaction state",
            nameof(InteractionsController.List) => "List incoming or outgoing pending interactions",
            nameof(InteractionsController.Accept) => "Accept a received interaction",
            nameof(InteractionsController.Reject) => "Reject a received interaction",
            _ => operation.Summary
        };
        operation.Description = "Bearer JWT and an active participant role are required. The acting user comes from the JWT. Acceptance and rejection are available to the target of an Unilateral interaction. See docs/Interactions_API.md.";
        operation.Responses.TryAdd("401", new OpenApiResponse { Description = "Missing or invalid authentication" });
        operation.Responses.TryAdd("403", new OpenApiResponse { Description = "Required role or responder permission is missing" });
    }
}
