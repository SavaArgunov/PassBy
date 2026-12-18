namespace PassByBack.DTO.Users;

public sealed record UserReviewsResponse(
    IReadOnlyList<UserReviewResponse> Items,
    int Page,
    int PageSize,
    bool HasMore,
    PublicProfileRating Rating);

public sealed record UserReviewResponse(
    long ReviewId,
    byte Rating,
    string? Comment,
    DateTime CreatedAtUtc,
    PublicReviewAuthor Author);

public sealed record PublicReviewAuthor(long? UserId, string? RoleCode, string? GivenName, string? FamilyName);
