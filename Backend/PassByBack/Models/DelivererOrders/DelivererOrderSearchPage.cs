using System.Text.Json.Serialization;
using PassByBack.Models.Search;

namespace PassByBack.Models.DelivererOrders;

public record DelivererOrderSearchPage(
    IReadOnlyList<DelivererOrderSearchResponse> Items,
    int Page,
    int PageSize,
    bool HasMore,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    SearchContextResponse? Context = null
);