namespace PassByBack.Models.Views;

/// <summary>Отриманий відгук із ролями основних сторін угоди.</summary>
public sealed class UserReviewDetails
{
    public long ReviewId { get; set; }
    public long AuthorUserId { get; set; }
    public string? AuthorRoleCode { get; set; }
    public long TargetUserId { get; set; }
    public string? TargetRoleCode { get; set; }
    public byte Rating { get; set; }
    public string? Comment { get; set; }
    public DateTime CreatedAtUtc { get; set; }
}
