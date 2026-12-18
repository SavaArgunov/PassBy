using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Users;

namespace PassByBack.Services;

public sealed class UserPublicProfileService(AppDbContext db)
{
    public async Task<UserPublicProfileResponse?> GetAsync(long userId, string roleCode,
        CancellationToken cancellationToken)
    {
        // Рейтинг та верифікація вже визначені vUserPublicProfile. Статистика
        // береться лише для тієї самої ролі, в одному SQL-запиті.
        var row = await (
            from profile in db.UserPublicProfiles.AsNoTracking()
            where profile.UserId == userId && profile.RoleCode == roleCode && profile.IsAvailable == true
            join statistics in db.UserActivityStatistics.AsNoTracking()
                on new { profile.UserId, profile.RoleCode } equals new { statistics.UserId, statistics.RoleCode }
                into matchingStatistics
            from statistics in matchingStatistics.DefaultIfEmpty()
            select new
            {
                profile.UserId,
                GivenName = profile.IsVerified == true ? profile.GivenName : null,
                FamilyName = profile.IsVerified == true ? profile.FamilyName : null,
                profile.RegisteredAtUtc,
                profile.IsVerified,
                profile.AverageRating,
                profile.ReviewCount,
                profile.HasRating,
                FulfilledDealCount = (long?)statistics.FulfilledDealCount,
                FailedDealCount = (long?)statistics.FailedDealCount,
                statistics.DealSuccessRatePercent
            }).SingleOrDefaultAsync(cancellationToken);

        if (row is null) return null;

        var publicStatistics = row.FulfilledDealCount.HasValue && row.FailedDealCount.HasValue
            ? new PublicProfileStatistics(row.FulfilledDealCount.Value, row.FailedDealCount.Value,
                row.DealSuccessRatePercent)
            : null;

        return new UserPublicProfileResponse(row.UserId, roleCode, row.GivenName, row.FamilyName,
            row.RegisteredAtUtc, row.IsVerified,
            new PublicProfileRating(row.AverageRating, row.ReviewCount, row.HasRating), publicStatistics);
    }
}
