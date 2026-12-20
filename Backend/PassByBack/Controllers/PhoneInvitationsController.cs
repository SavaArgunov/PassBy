using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.OpenApi.Models;
using PassByBack.Authorization;
using PassByBack.DTO.Deals;
using PassByBack.Services.Deals;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace PassByBack.Controllers;

[ApiController]
[Authorize(Policy = AppPolicies.RequireDeliveryRequester)]
[Route("api/deals/{dealId:long:min(1)}/participants/{participantId:long:min(1)}/invitation")]
[TypeFilter(typeof(DealExceptionFilter))]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
[ProducesResponseType(401), ProducesResponseType(403), ProducesResponseType(404), ProducesResponseType(503)]
public sealed class PhoneInvitationsController : ControllerBase
{
    [HttpPost]
    [ProducesResponseType(typeof(PhoneInvitationLink), 200)]
    [ProducesResponseType(409), ProducesResponseType(429)]
    public Task<PhoneInvitationLink> Issue(long dealId, long participantId, CancellationToken ct) =>
        throw new DealException(DealErrors.PhoneInvitationsDisabled);

    [HttpGet]
    [ProducesResponseType(typeof(PhoneInvitationStatus), 200)]
    [ProducesResponseType(409)]
    public Task<PhoneInvitationStatus> Get(long dealId, long participantId, CancellationToken ct) =>
        throw new DealException(DealErrors.PhoneInvitationsDisabled);

}

public sealed class PhoneInvitationOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        var method = context.MethodInfo;
        if (method.DeclaringType == typeof(PhoneInvitationsController))
        {
            var issue = method.Name == nameof(PhoneInvitationsController.Issue);
            operation.Summary = issue ? "Issue or replace a Telegram invitation" : "Check phone participant and invitation status";
            operation.Description = "Temporarily unavailable. Returns 503 invitation_service_unavailable.";
        }
        else if (method.DeclaringType == typeof(DealsController) && method.Name == nameof(DealsController.CreateParticipant))
        {
            operation.Summary = "Create a delivery participant as the requester";
            operation.Description = "Bearer JWT. DeliveryRequester and TrustedConnection are supported. PhoneParticipant is temporarily unavailable and returns 503.";
        }
        else if (method.DeclaringType == typeof(DealsController) && method.Name == nameof(DealsController.Confirm))
        {
            operation.Description = "Bearer JWT. Confirm the expected revision. Final agreement requires active participants. Pending or rejected participant returns 400 participant_unavailable.";
        }
        else return;
        operation.Security = [new OpenApiSecurityRequirement
        {
            [new OpenApiSecurityScheme { Reference = new OpenApiReference { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = []
        }];
    }
}
