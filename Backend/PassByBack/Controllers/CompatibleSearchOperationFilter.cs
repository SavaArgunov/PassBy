using Microsoft.OpenApi.Models;
using Swashbuckle.AspNetCore.SwaggerGen;
using PassByBack.Models.DelivererOrders;
using PassByBack.Services;

namespace PassByBack.Controllers;

public sealed class CompatibleSearchOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (context.MethodInfo.DeclaringType != typeof(DelivererOrderSearchController) &&
            context.MethodInfo.DeclaringType != typeof(RequesterOrderSearchController)) return;
        operation.Description = "Bearer JWT обязателен. Поиск по initiatorOrderId использует актуальный собственный заказ, " +
            "флаги параметров, предварительный географический порог 25 км и сортировку по дополнительному дорожному времени. " +
            "GET курьеров без initiatorOrderId сохраняет ручные фильтры. Подробности и ошибки — docs/SCRUM-84-search-api.md.";
        operation.Security = [new OpenApiSecurityRequirement
        {
            [new OpenApiSecurityScheme { Reference = new OpenApiReference { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = Array.Empty<string>()
        }];
        if (context.MethodInfo.DeclaringType == typeof(DelivererOrderSearchController) &&
            context.MethodInfo.Name == nameof(DelivererOrderSearchController.Search))
        {
            operation.Responses["200"] = new OpenApiResponse
            {
                Description = "Manual search or order-based search",
                Content = new Dictionary<string, OpenApiMediaType>
                {
                    ["application/json"] = new OpenApiMediaType { Schema = new OpenApiSchema
                    {
                        OneOf = [context.SchemaGenerator.GenerateSchema(typeof(DelivererOrderSearchPage), context.SchemaRepository),
                            context.SchemaGenerator.GenerateSchema(typeof(CompatibleOrderPage), context.SchemaRepository)]
                    } }
                }
            };
        }
        foreach (var (code, description) in new[] { ("400", "Invalid input"), ("401", "Authentication required"),
            ("403", "Role unavailable"), ("404", "Order unavailable"), ("409", "Orders changed during search"),
            ("422", "Route cannot be evaluated or too many candidates"), ("502", "Invalid routing response"),
            ("503", "Routing unavailable"), ("504", "Routing timeout") })
            operation.Responses.TryAdd(code, new OpenApiResponse { Description = description });
    }
}
