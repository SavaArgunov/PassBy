namespace PassByBack.DTO.Users;

public sealed record UserPublicProfileResponse(
    long UserId,
    string RoleCode,
    string? GivenName,
    string? FamilyName,
    DateTime RegisteredAtUtc,
    bool? IsVerified,
    PublicProfileRating Rating,
    PublicProfileStatistics? Statistics);

public sealed record PublicProfileRating(decimal? AverageRating, long ReviewCount, bool HasRating);

public sealed record PublicProfileStatistics(
    long FulfilledDealCount,
    long FailedDealCount,
    decimal? DealSuccessRatePercent);
