using Microsoft.OpenApi.Models;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace PassByBack.Controllers;

public sealed class TrustedConnectionOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (context.MethodInfo.DeclaringType != typeof(TrustedConnectionsController)) return;
        operation.Summary = context.MethodInfo.Name switch
        {
            nameof(TrustedConnectionsController.Create) => "Send a trusted connection request",
            nameof(TrustedConnectionsController.Requests) => "List incoming or outgoing pending requests",
            nameof(TrustedConnectionsController.Accept) => "Accept a received request",
            nameof(TrustedConnectionsController.Reject) => "Reject a received request",
            nameof(TrustedConnectionsController.People) => "List active trusted persons",
            _ => operation.Summary
        };
        operation.Description = "Bearer authentication required. The acting user is taken from the JWT. See docs/SCRUM-168-169-trusted-connections-api.md.";
    }
}
