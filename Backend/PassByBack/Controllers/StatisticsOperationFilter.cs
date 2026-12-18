using Microsoft.OpenApi.Any;
using Microsoft.OpenApi.Models;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace PassByBack.Controllers;

public sealed class StatisticsOperationFilter : IOperationFilter
{
    public void Apply(OpenApiOperation operation, OperationFilterContext context)
    {
        if (context.MethodInfo.DeclaringType != typeof(UserStatisticsController)) return;

        if (context.MethodInfo.Name == nameof(UserStatisticsController.GetGeography))
        {
            ApplyGeography(operation, context);
            return;
        }

        operation.Summary = "Статистика активности текущего пользователя";
        operation.Description = "Bearer JWT обязателен. Данные объединяют обе роли. " +
            "Учитываются основные участники взаимодействий. При отсутствии финальных сделок процент равен null. " +
            "Популярная роль определяется по числу взаимодействий. При ничьей или отсутствии активности она равна null.";
        operation.Security = new List<OpenApiSecurityRequirement>
        {
            new() { [new OpenApiSecurityScheme { Reference = new OpenApiReference
                { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = Array.Empty<string>() }
        };

        var response = operation.Responses["200"];
        response.Description = "Статистика текущего пользователя";
        response.Content["application/json"].Examples = new Dictionary<string, OpenApiExample>
        {
            ["activity"] = new() { Summary = "Пользователь с активностью", Value = Example(false) },
            ["newUser"] = new() { Summary = "Новый пользователь", Value = Example(true) }
        };
        operation.Responses["401"].Description = "Отсутствует или недействителен токен";
        operation.Responses["500"].Description = "Ошибка получения статистики";

        var descriptions = new Dictionary<string, string>
        {
            ["totalDealCount"] = "Всего циклов переговоров",
            ["agreedDealCount"] = "Количество заключённых сделок",
            ["activeDealCount"] = "Активные сделки, включая активные неопределённые состояния",
            ["draftDealCount"] = "Циклы в состоянии Draft",
            ["fulfilledDealCount"] = "Выполненные сделки",
            ["failedDealCount"] = "Циклы в состоянии Failed",
            ["undefinedDealCount"] = "Сделки с неопределённым состоянием",
            ["handoverConfirmedCount"] = "Сделки с подтверждённой передачей курьеру",
            ["deliveryConfirmedCount"] = "Сделки с подтверждённым вручением",
            ["dealSuccessRatePercent"] = "Процент Fulfilled среди Fulfilled и Failed, null без финальных циклов",
            ["uniqueCounterpartyCount"] = "Количество разных основных контрагентов во взаимодействиях",
            ["uniqueMutualCounterpartyCount"] = "Количество разных основных контрагентов во взаимных взаимодействиях",
            ["delivererInteractionCount"] = "Взаимодействия в роли курьера",
            ["deliveryRequesterInteractionCount"] = "Взаимодействия в роли заказчика",
            ["mostPopularRoleCode"] = "Роль с большим числом взаимодействий, null при ничьей или отсутствии активности",
            ["isRolePopularityTied"] = "Признак равных ненулевых количеств взаимодействий по ролям",
            ["totalInteractionCount"] = "Все взаимодействия",
            ["unilateralInteractionCount"] = "Взаимодействия в состоянии Unilateral",
            ["mutualInteractionCount"] = "Взаимодействия в состоянии Mutual",
            ["rejectedInteractionCount"] = "Взаимодействия в состоянии Rejected"
        };
        foreach (var schemaName in new[] { "DealStatistics", "CounterpartyStatistics", "RoleStatistics", "InteractionStatistics" })
            foreach (var property in context.SchemaRepository.Schemas[schemaName].Properties)
                if (descriptions.TryGetValue(property.Key, out var description))
                    property.Value.Description = description;
    }

    private static void ApplyGeography(OpenApiOperation operation, OperationFilterContext context)
    {
        operation.Summary = "Географическая статистика текущего пользователя";
        operation.Description = "Bearer JWT обязателен. Возвращаются все ячейки обеих ролей. " +
            "Координаты — центры ячеек в градусах, округлённые SQL до 0,01 градуса. " +
            "Учитываются подтверждённые точки передачи и вручения. Ранг может совпадать у нескольких ячеек.";
        operation.Security = new List<OpenApiSecurityRequirement>
        {
            new() { [new OpenApiSecurityScheme { Reference = new OpenApiReference
                { Type = ReferenceType.SecurityScheme, Id = "Bearer" } }] = Array.Empty<string>() }
        };
        var response = operation.Responses["200"];
        response.Description = "Все географические ячейки пользователя";
        response.Content["application/json"].Examples = new Dictionary<string, OpenApiExample>
        {
            ["activity"] = new() { Summary = "Есть подтверждённые точки", Value = new OpenApiObject
            {
                ["items"] = new OpenApiArray { new OpenApiObject
                {
                    ["latitude"] = new OpenApiDouble(50.45), ["longitude"] = new OpenApiDouble(30.52),
                    ["activityPointCount"] = new OpenApiLong(4), ["distinctDealCount"] = new OpenApiLong(3),
                    ["activityRank"] = new OpenApiLong(1)
                } }
            } },
            ["empty"] = new() { Summary = "Нет подтверждённых точек", Value = new OpenApiObject
                { ["items"] = new OpenApiArray() } }
        };
        operation.Responses["401"].Description = "Отсутствует или недействителен токен";
        operation.Responses["500"].Description = "Ошибка получения статистики";
        var fields = context.SchemaRepository.Schemas["UserGeographicActivityItem"].Properties;
        fields["latitude"].Description = "Широта центра ячейки в градусах, decimal(9,2), может быть null";
        fields["longitude"].Description = "Долгота центра ячейки в градусах, decimal(9,2), может быть null";
        fields["activityPointCount"].Description = "Количество подтверждённых точек передачи и вручения в ячейке";
        fields["distinctDealCount"].Description = "Количество разных циклов переговоров в ячейке";
        fields["activityRank"].Description = "Ранг по числу точек, затем по числу разных сделок, с совпадениями";
    }

    private static OpenApiObject Example(bool empty)
    {
        IOpenApiAny Count(int value) => new OpenApiLong(empty ? 0 : value);
        return new OpenApiObject
        {
            ["dealsAndDeliveries"] = new OpenApiObject
            {
                ["totalDealCount"] = Count(2), ["agreedDealCount"] = Count(1),
                ["activeDealCount"] = Count(0), ["draftDealCount"] = Count(0),
                ["fulfilledDealCount"] = Count(1), ["failedDealCount"] = Count(1),
                ["undefinedDealCount"] = Count(0), ["handoverConfirmedCount"] = Count(1),
                ["deliveryConfirmedCount"] = Count(1),
                ["dealSuccessRatePercent"] = empty ? new OpenApiNull() : new OpenApiDouble(50)
            },
            ["uniqueUsers"] = new OpenApiObject
            {
                ["uniqueCounterpartyCount"] = Count(3), ["uniqueMutualCounterpartyCount"] = Count(2)
            },
            ["roles"] = new OpenApiObject
            {
                ["delivererInteractionCount"] = Count(3), ["deliveryRequesterInteractionCount"] = Count(1),
                ["mostPopularRoleCode"] = empty ? new OpenApiNull() : new OpenApiString("Deliverer"),
                ["isRolePopularityTied"] = new OpenApiBoolean(false)
            },
            ["interactions"] = new OpenApiObject
            {
                ["totalInteractionCount"] = Count(4), ["unilateralInteractionCount"] = Count(1),
                ["mutualInteractionCount"] = Count(2), ["rejectedInteractionCount"] = Count(1)
            }
        };
    }
}
