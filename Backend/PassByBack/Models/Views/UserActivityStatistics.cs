namespace PassByBack.Models.Views;

public sealed class UserActivityStatistics
{
    public long UserId { get; set; }
    public string? RoleCode { get; set; }
    public long TotalInteractionCount { get; set; }
    public long UnilateralInteractionCount { get; set; }
    public long MutualInteractionCount { get; set; }
    public long RejectedInteractionCount { get; set; }
    public long UniqueCounterpartyCount { get; set; }
    public long UniqueMutualCounterpartyCount { get; set; }
    public long TotalDealCount { get; set; }
    public long AgreedDealCount { get; set; }
    public long ActiveDealCount { get; set; }
    public long DraftDealCount { get; set; }
    public long FulfilledDealCount { get; set; }
    public long FailedDealCount { get; set; }
    public long UndefinedDealCount { get; set; }
    public long HandoverConfirmedCount { get; set; }
    public long DeliveryConfirmedCount { get; set; }
    public decimal? DealSuccessRatePercent { get; set; }
    public long DelivererInteractionCount { get; set; }
    public long DeliveryRequesterInteractionCount { get; set; }
    public string? MostPopularRoleCode { get; set; }
    public bool? IsRolePopularityTied { get; set; }
}
