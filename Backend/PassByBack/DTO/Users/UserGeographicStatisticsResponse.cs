namespace PassByBack.DTO.Users;

public sealed record UserGeographicStatisticsResponse(IReadOnlyList<UserGeographicActivityItem> Items);

public sealed record UserGeographicActivityItem(
    decimal? Latitude,
    decimal? Longitude,
    long? ActivityPointCount,
    long? DistinctDealCount,
    long? ActivityRank);
