using Microsoft.AspNetCore.Identity;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Models.Entities;
using PassByBack.Services.Verification;

namespace PassByBack.Services;

public enum CredentialChangeResult { Success, VerificationRequired, InvalidPassword, Conflict }

public sealed class AccountCredentialsService(
    AppDbContext db, IPasswordHasher<UserAccount> hasher, VerificationService verification)
{
    private async Task<(CredentialChangeResult Result, UserAccount? User)> AuthorizeAsync(
        long userId, string password, CancellationToken ct)
    {
        var status = await verification.GetStatusAsync(userId, ct);
        var attempt = status.LastAttempt;
        if (attempt is null || attempt.VerificationCode != "Succeeded" || attempt.ValidUntilUtc <= DateTime.UtcNow || attempt.ValidUntilUtc is null)
            return (CredentialChangeResult.VerificationRequired, null);

        var user = await db.UserAccounts.AsNoTracking().Include(x => x.PasswordCredential)
            .SingleOrDefaultAsync(x => x.UserId == userId && !x.IsBlocked, ct);
        if (user is null || hasher.VerifyHashedPassword(user, user.PasswordCredential.PasswordHash, password) == PasswordVerificationResult.Failed)
            return (CredentialChangeResult.InvalidPassword, null);
        return (CredentialChangeResult.Success, user);
    }

    public async Task<CredentialChangeResult> ChangeEmailAsync(long userId, string email, string password, CancellationToken ct)
    {
        var (result, user) = await AuthorizeAsync(userId, password, ct);
        if (user is null) return result;
        email = email.Trim().ToLowerInvariant();
        try
        {
            var count = await db.UserAccounts.Where(x => x.UserId == userId && !x.IsBlocked &&
                    EF.Functions.Collate(x.PasswordCredential.PasswordHash, "Latin1_General_100_BIN2") == user.PasswordCredential.PasswordHash)
                .ExecuteUpdateAsync(s => s.SetProperty(x => x.EmailAddress, email), ct);
            return count == 1 ? CredentialChangeResult.Success : CredentialChangeResult.Conflict;
        }
        catch (SqlException ex) when (ex.Number is 2601 or 2627)
        {
            return CredentialChangeResult.Conflict;
        }
    }

    public async Task<CredentialChangeResult> ChangePasswordAsync(long userId, string current, string next, CancellationToken ct)
    {
        var (result, user) = await AuthorizeAsync(userId, current, ct);
        if (user is null) return result;
        var oldHash = user.PasswordCredential.PasswordHash;
        var newHash = hasher.HashPassword(user, next);
        var now = DateTime.UtcNow;
        var count = await db.PasswordCredentials.Where(x => x.CredentialId == user.CredentialId &&
                EF.Functions.Collate(x.PasswordHash, "Latin1_General_100_BIN2") == oldHash &&
                db.UserAccounts.Any(a => a.UserId == userId && !a.IsBlocked && a.CredentialId == x.CredentialId))
            .ExecuteUpdateAsync(s => s.SetProperty(x => x.PasswordHash, newHash).SetProperty(x => x.ChangedAtUtc, now), ct);
        return count == 1 ? CredentialChangeResult.Success : CredentialChangeResult.Conflict;
    }
}
