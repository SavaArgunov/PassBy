using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Users;

namespace PassByBack.Services;

public sealed class UserReviewsService(AppDbContext db)
{
    public async Task<UserReviewsResponse?> GetAsync(long actorUserId, long userId, string roleCode,
        int page, int pageSize, bool oldestFirst, CancellationToken cancellationToken)
    {
        var profiles = db.UserPublicProfiles.AsNoTracking();
        var target = profiles.Where(p => p.UserId == userId && p.RoleCode == roleCode);

        // Власник бачить репутацію своєї активної ролі навіть без чинної верифікації.
        target = actorUserId == userId
            ? target.Where(p => !p.IsAccountBlocked && !p.IsRoleBlocked)
            : target.Where(p => p.IsAvailable == true);

        var reviews = db.UserReviewDetails.AsNoTracking()
            .Where(r => r.TargetUserId == userId && r.TargetRoleCode == roleCode);
        var orderedReviews = oldestFirst
            ? reviews.OrderBy(r => r.CreatedAtUtc).ThenBy(r => r.ReviewId)
            : reviews.OrderByDescending(r => r.CreatedAtUtc).ThenByDescending(r => r.ReviewId);
        var reviewPage = orderedReviews.Skip((page - 1) * pageSize).Take(pageSize + 1);

        // Перевірка видимості, рейтинг і сторінка читаються одним SQL-запитом.
        // Порожня сторінка зберігає рядок рейтингу. Недоступний автор не приховує сам відгук.
        var query =
            from profile in target
            join review in reviewPage on new { profile.UserId, profile.RoleCode }
                equals new { UserId = review.TargetUserId, RoleCode = review.TargetRoleCode } into reviewsByRole
            from review in reviewsByRole.DefaultIfEmpty()
            join author in profiles.Where(p => p.IsAvailable == true)
                on new { UserId = (long?)review.AuthorUserId, RoleCode = review.AuthorRoleCode }
                equals new { UserId = (long?)author.UserId, author.RoleCode } into publicAuthors
            from author in publicAuthors.DefaultIfEmpty()
            select new
            {
                profile.AverageRating,
                profile.ReviewCount,
                profile.HasRating,
                ReviewId = (long?)review.ReviewId,
                Rating = (byte?)review.Rating,
                review.Comment,
                CreatedAtUtc = (DateTime?)review.CreatedAtUtc,
                AuthorUserId = (long?)author.UserId,
                AuthorRoleCode = author.RoleCode,
                AuthorGivenName = author.IsVerified == true ? author.GivenName : null,
                AuthorFamilyName = author.IsVerified == true ? author.FamilyName : null
            };

        var ordered = oldestFirst
            ? query.OrderBy(r => r.CreatedAtUtc).ThenBy(r => r.ReviewId)
            : query.OrderByDescending(r => r.CreatedAtUtc).ThenByDescending(r => r.ReviewId);
        var rows = await ordered.ToListAsync(cancellationToken);

        if (rows.Count == 0) return null;

        var rating = new PublicProfileRating(rows[0].AverageRating, rows[0].ReviewCount, rows[0].HasRating);
        var items = rows.Where(r => r.ReviewId.HasValue).Take(pageSize)
            .Select(r => new UserReviewResponse(r.ReviewId!.Value, r.Rating!.Value, r.Comment, r.CreatedAtUtc!.Value,
                new PublicReviewAuthor(r.AuthorUserId, r.AuthorRoleCode, r.AuthorGivenName, r.AuthorFamilyName)))
            .ToList();

        return new UserReviewsResponse(items, page, pageSize, rows.Count > pageSize, rating);
    }
}
