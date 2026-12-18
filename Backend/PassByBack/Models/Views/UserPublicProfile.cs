namespace PassByBack.Models.Views;

/// <summary>Поточний публічний профіль користувача за однією роллю.</summary>
public sealed class UserPublicProfile
{
    public long UserId { get; set; }
    public string? RoleCode { get; set; }
    public string? GivenName { get; set; }
    public string? FamilyName { get; set; }
    public bool? IsVerified { get; set; }
    public DateTime RegisteredAtUtc { get; set; }
    public decimal? AverageRating { get; set; }
    public long ReviewCount { get; set; }
    public bool HasRating { get; set; }
    public bool IsAccountBlocked { get; set; }
    public bool IsRoleBlocked { get; set; }
    public bool? IsAvailable { get; set; }
}
