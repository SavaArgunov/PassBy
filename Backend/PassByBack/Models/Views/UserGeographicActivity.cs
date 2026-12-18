namespace PassByBack.Models.Views;

public sealed class UserGeographicActivity
{
    public long UserId { get; set; }
    public string? RoleCode { get; set; }
    public decimal? Latitude { get; set; }
    public decimal? Longitude { get; set; }
    public long? ActivityPointCount { get; set; }
    public long? DistinctDealCount { get; set; }
    public long? ActivityRank { get; set; }
}
