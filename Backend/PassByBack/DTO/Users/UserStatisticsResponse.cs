namespace PassByBack.DTO.Users;

public sealed record UserStatisticsResponse(
    DealStatistics DealsAndDeliveries,
    CounterpartyStatistics UniqueUsers,
    RoleStatistics Roles,
    InteractionStatistics Interactions);

public sealed record DealStatistics(
    long TotalDealCount, long AgreedDealCount, long ActiveDealCount, long DraftDealCount,
    long FulfilledDealCount, long FailedDealCount, long UndefinedDealCount,
    long HandoverConfirmedCount, long DeliveryConfirmedCount, decimal? DealSuccessRatePercent);

public sealed record CounterpartyStatistics(long UniqueCounterpartyCount, long UniqueMutualCounterpartyCount);

public sealed record RoleStatistics(
    long DelivererInteractionCount, long DeliveryRequesterInteractionCount,
    string? MostPopularRoleCode, bool? IsRolePopularityTied);

public sealed record InteractionStatistics(
    long TotalInteractionCount, long UnilateralInteractionCount,
    long MutualInteractionCount, long RejectedInteractionCount);
