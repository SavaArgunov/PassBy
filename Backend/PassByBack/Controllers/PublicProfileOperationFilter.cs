using Microsoft.OpenApi.Models;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace PassByBack.Controllers;

public sealed class PublicProfileOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (context.MethodInfo.DeclaringType != typeof(UserPublicProfileController)) return;

        operation.Summary = "Публичный профиль пользователя по роли";
        operation.Description = "Bearer JWT и активная роль курьера или заказчика обязательны. " +
            "role — Deliverer или DeliveryRequester. Профиль содержит только публичные сведения выбранной роли.";
        operation.Security = new List<OpenApiSecurityRequirement>
        {
            new() { [new OpenApiSecurityScheme { Reference = new OpenApiReference
                { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = Array.Empty<string>() }
        };
        operation.Responses["404"].Description = "Профиль выбранной роли отсутствует или недоступен";
    }
}
