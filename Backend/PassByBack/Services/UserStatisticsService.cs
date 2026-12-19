using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Users;

namespace PassByBack.Services;

public sealed class UserStatisticsService(AppDbContext db)
{
    public async Task<UserGeographicStatisticsResponse> GetGeographyAsync(long userId, CancellationToken cancellationToken)
    {
        var items = await db.UserGeographicActivity.AsNoTracking()
            .Where(x => x.UserId == userId && x.RoleCode == "All")
            .OrderBy(x => x.ActivityRank).ThenBy(x => x.Latitude).ThenBy(x => x.Longitude)
            .Select(x => new UserGeographicActivityItem(x.Latitude, x.Longitude,
                x.ActivityPointCount, x.DistinctDealCount, x.ActivityRank))
            .ToListAsync(cancellationToken);

        return new UserGeographicStatisticsResponse(items);
    }

    public async Task<UserStatisticsResponse> GetAsync(long userId, CancellationToken cancellationToken)
    {
        var statistics = await db.UserActivityStatistics.AsNoTracking()
            .Where(x => x.UserId == userId && x.RoleCode == "All")
            .SingleOrDefaultAsync(cancellationToken);

        if (statistics is null)
            throw new InvalidOperationException("The current account has no aggregate statistics row.");

        return new UserStatisticsResponse(
            new DealStatistics(statistics.TotalDealCount, statistics.AgreedDealCount,
                statistics.ActiveDealCount, statistics.DraftDealCount, statistics.FulfilledDealCount,
                statistics.FailedDealCount, statistics.UndefinedDealCount,
                statistics.HandoverConfirmedCount, statistics.DeliveryConfirmedCount,
                statistics.DealSuccessRatePercent),
            new CounterpartyStatistics(statistics.UniqueCounterpartyCount, statistics.UniqueMutualCounterpartyCount),
            new RoleStatistics(statistics.DelivererInteractionCount, statistics.DeliveryRequesterInteractionCount,
                statistics.MostPopularRoleCode, statistics.IsRolePopularityTied),
            new InteractionStatistics(statistics.TotalInteractionCount, statistics.UnilateralInteractionCount,
                statistics.MutualInteractionCount, statistics.RejectedInteractionCount));
    }
}
