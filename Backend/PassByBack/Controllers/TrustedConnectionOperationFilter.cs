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
            nameof(TrustedConnectionsController.Terminate) => "Terminate an active trusted connection",
            nameof(TrustedConnectionsController.Search) => "Find a user by an exact confirmed phone number",
            _ => operation.Summary
        };
        operation.Description = context.MethodInfo.Name switch
        {
            nameof(TrustedConnectionsController.Search) => "Requires Bearer JWT and an active role. JSON phoneNumber must be an exact confirmed E.164 number. Limit: 10 requests per minute per user per instance. Returns 404 for no result or self.",
            nameof(TrustedConnectionsController.Terminate) => "Requires Bearer JWT. Only a participant may terminate an active connection. An active agreed deal may block termination with 409.",
            _ => "Bearer authentication required. The acting user is taken from the JWT. See docs/SCRUM-168-169-trusted-connections-api.md."
        };
    }
}
