using System.ComponentModel.DataAnnotations;

namespace PassByBack.Models.DelivererOrders;

public sealed class OrderContextSearchRequest
{
    [Range(1, long.MaxValue)] public long InitiatorOrderId { get; set; }
    public bool UseWeight { get; set; } = true;
    public bool UseLength { get; set; } = true;
    public bool UseDepth { get; set; } = true;
    public bool UseHeight { get; set; } = true;
    public bool UsePrice { get; set; } = true;
    [DisplayFormat(ConvertEmptyStringToNull = false)]
    [MinLength(1)]
    [RegularExpression("^detourAsc$")]
    public string? SortBy { get; set; }
}
