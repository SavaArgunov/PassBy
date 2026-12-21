using System.Data;
using System.Data.Common;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.DTO.Users;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services;

public sealed class TrustedRequestProcessedException : Exception;

public sealed class TrustedConnectionsService(AppDbContext db)
{
    private static DateTime Utc(DateTime value) => DateTime.SpecifyKind(value, DateTimeKind.Utc);
    private static TrustedRequest MapRequest(DbDataReader r) => new(
        r.GetInt64(r.GetOrdinal("requestId")), r.GetInt64(r.GetOrdinal("initiatorUserId")),
        r.GetInt64(r.GetOrdinal("receiverUserId")), r.IsDBNull(r.GetOrdinal("connectionCode")) ? null : r.GetString(r.GetOrdinal("connectionCode")),
        Utc(r.GetDateTime(r.GetOrdinal("requestSendedAtUtc"))), r.IsDBNull(r.GetOrdinal("connectionId")) ? null : r.GetInt64(r.GetOrdinal("connectionId")),
        r.IsDBNull(r.GetOrdinal("connectionCreatedAtUtc")) ? null : Utc(r.GetDateTime(r.GetOrdinal("connectionCreatedAtUtc"))));

    public Task<TrustedRequest> CreateAsync(long actor, long receiver, CancellationToken ct) => db.ExecuteProcedureAsync(
        "dbo.CreateTrustedConnectionRequest", [BigIntParameter("@SenderUserId", actor), BigIntParameter("@ReceiverUserId", receiver)], MapRequest, ct);

    public Task<TrustedRequest> TerminateAsync(long actor, long connectionId, CancellationToken ct) => db.ExecuteProcedureAsync(
        "dbo.TerminateTrustedConnection", [BigIntParameter("@ConnectionId", connectionId), BigIntParameter("@ActorUserId", actor)], MapRequest, ct);

    public async Task<TrustedUserSearchResult?> SearchByPhoneAsync(long actor, string phoneNumber, CancellationToken ct)
    {
        var connection = db.Database.GetDbConnection();
        var close = connection.State != ConnectionState.Open;
        if (close) await db.Database.OpenConnectionAsync(ct);
        long? userId = null;
        try
        {
            await using var cmd = connection.CreateCommand();
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandText = "dbo.FindUserByConfirmedPhoneNumber";
            cmd.Parameters.Add(BigIntParameter("@ActorUserId", actor));
            cmd.Parameters.Add(NVarCharParameter("@PhoneNumber", phoneNumber, 4000));
            await using var reader = await cmd.ExecuteReaderAsync(ct);
            if (await reader.ReadAsync(ct)) userId = reader.GetInt64(reader.GetOrdinal("userId"));
            if (await reader.ReadAsync(ct)) throw new InvalidOperationException("Phone search returned more than one user.");
        }
        finally { if (close) await db.Database.CloseConnectionAsync(); }
        if (userId is null || userId == actor) return null;

        var roles = await db.UserPublicProfiles.AsNoTracking()
            .Where(p => p.UserId == userId && p.IsAvailable == true && p.RoleCode != null)
            .Select(p => new TrustedPublicRole(p.RoleCode!, p.GivenName, p.FamilyName)).ToListAsync(ct);
        return new TrustedUserSearchResult(userId.Value, roles);
    }

    public async Task<TrustedRequest?> RespondAsync(long actor, long requestId, bool accept, CancellationToken ct)
    {
        // Receiver identity is immutable; the procedure serializes and checks the state transition.
        var requests = await ListAsync(actor, null, ct);
        var request = requests.FirstOrDefault(r => r.RequestId == requestId && r.ReceiverUserId == actor);
        if (request is null) return null;
        if (request.ConnectionCode != "Pending") throw new TrustedRequestProcessedException();
        return await db.ExecuteProcedureAsync("dbo.RespondTrustedConnectionRequest",
            [BigIntParameter("@RequestId", requestId), BigIntParameter("@ActorUserId", actor), new Microsoft.Data.SqlClient.SqlParameter("@Accept", SqlDbType.Bit) { Value = accept }], MapRequest, ct);
    }

    public async Task<List<TrustedRequest>> ListAsync(long actor, string? status, CancellationToken ct)
    {
        var connection = db.Database.GetDbConnection();
        var close = connection.State != ConnectionState.Open;
        if (close) await db.Database.OpenConnectionAsync(ct);
        try
        {
            await using var cmd = connection.CreateCommand();
            cmd.CommandType = CommandType.StoredProcedure;
            cmd.CommandText = "dbo.GetUserTrustedConnections";
            cmd.Parameters.Add(BigIntParameter("@UserId", actor));
            cmd.Parameters.Add(VarCharParameter("@ConnectionCode", status, 64));
            await using var reader = await cmd.ExecuteReaderAsync(ct);
            var result = new List<TrustedRequest>();
            while (await reader.ReadAsync(ct)) result.Add(MapRequest(reader));
            return result;
        }
        finally { if (close) await db.Database.CloseConnectionAsync(); }
    }

    public async Task<IReadOnlyList<TrustedPerson>> PeopleAsync(long actor, CancellationToken ct)
    {
        var connections = await ListAsync(actor, "Active", ct);
        var ids = connections.Select(x => x.InitiatorUserId == actor ? x.ReceiverUserId : x.InitiatorUserId).Distinct().ToArray();
        var profiles = await db.UserPublicProfiles.AsNoTracking().Where(p => ids.Contains(p.UserId) && p.IsAvailable == true)
            .Select(p => new { p.UserId, p.RoleCode, p.GivenName, p.FamilyName }).ToListAsync(ct);
        return connections.Where(x => x.ConnectionId.HasValue).Select(x => {
            var id = x.InitiatorUserId == actor ? x.ReceiverUserId : x.InitiatorUserId;
            return new TrustedPerson(id, x.ConnectionId!.Value, x.ConnectionCreatedAtUtc, profiles.Where(p => p.UserId == id && p.RoleCode != null)
                .Select(p => new TrustedPublicRole(p.RoleCode!, p.GivenName, p.FamilyName)).ToList());
        }).ToList();
    }
}
