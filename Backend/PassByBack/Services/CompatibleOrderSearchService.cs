using System.Data;
using System.Text.Json;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Models.DelivererOrders;

namespace PassByBack.Services;

public sealed class SearchConflictException : Exception;
public sealed class SearchCapacityException : Exception;

public sealed record SearchCompatibility(double OriginalSeconds, double DeliverySeconds, double DetourSeconds);
public sealed record CompatibleOrder(SearchPair Order, SearchCompatibility Compatibility);
public sealed record CompatibleOrderPage(IReadOnlyList<CompatibleOrder> Items, int Page, int PageSize, bool HasMore);

// Only public order fields and the selected user's own order are projected.
public sealed record SearchPair
{
    public long DelivererIntentId { get; set; }
    public long AuthorDelivererUserId { get; set; }
    public long DeliveryRequesterIntentId { get; set; }
    public long AuthorDeliveryRequesterUserId { get; set; }
    public long DeliveryRequesterShipmentId { get; set; }
    public double StartLatitude { get; set; }
    public double StartLongitude { get; set; }
    public double EndLatitude { get; set; }
    public double EndLongitude { get; set; }
    public double ReceivingLatitude { get; set; }
    public double ReceivingLongitude { get; set; }
    public double DestinationLatitude { get; set; }
    public double DestinationLongitude { get; set; }
    public DateTime DepartureTimeAtUtc { get; set; }
    public DateTime TargetCreatedAtUtc { get; set; }
    public decimal? AvailableMaxWeight { get; set; }
    public decimal? AvailableMaxLength { get; set; }
    public decimal? AvailableMaxDepth { get; set; }
    public decimal? AvailableMaxHeight { get; set; }
    public decimal? MinRewardReceived { get; set; }
    public decimal? MaxRewardReceived { get; set; }
    public decimal? MinPriceWithoutCommission { get; set; }
    public decimal? MaxPriceWithoutCommission { get; set; }
    public string ShipmentName { get; set; } = null!;
    public string? ShipmentDescription { get; set; }
    public decimal ShipmentWeight { get; set; }
    public decimal ShipmentLength { get; set; }
    public decimal ShipmentDepth { get; set; }
    public decimal ShipmentHeight { get; set; }
    public string? AuthorGivenName { get; set; }
    public string? AuthorFamilyName { get; set; }
    public decimal? AuthorAverageRating { get; set; }
    public long AuthorReviewCount { get; set; }
    public bool AuthorIsVerified { get; set; }
}

public sealed class CompatibleOrderSearchService(AppDbContext db, IRoutingService routing)
{
    // Bound a single request's routing work without presenting an incomplete result as complete.
    private const int CandidateLimit = 250;

    public async Task<CompatibleOrderPage> SearchAsync(long actor, string role, OrderContextSearchRequest request,
        int page, int pageSize, long? targetId, CancellationToken ct)
    {
        var ids = await CandidateIdsAsync(actor, role, request, targetId, ct);
        if (ids.Count > CandidateLimit) throw new SearchCapacityException();
        if (ids.Count == 0) return new CompatibleOrderPage([], page, pageSize, false);

        var pairs = await ReadPairsAsync(actor, role, request.InitiatorOrderId, ids, ct);
        if (pairs.Count != ids.Count) throw new SearchConflictException();
        var results = await CalculateAsync(pairs, role, routing, ct);

        // A route request can take time. Recheck both the candidate set and projected CURRENT data.
        var currentIds = await CandidateIdsAsync(actor, role, request, targetId, ct);
        if (!ids.Order().SequenceEqual(currentIds.Order())) throw new SearchConflictException();
        var current = await ReadPairsAsync(actor, role, request.InitiatorOrderId, ids, ct);
        if (!pairs.OrderBy(x => x.DelivererIntentId).ThenBy(x => x.DeliveryRequesterIntentId)
            .SequenceEqual(current.OrderBy(x => x.DelivererIntentId).ThenBy(x => x.DeliveryRequesterIntentId)))
            throw new SearchConflictException();
        return Paginate(results, role, page, pageSize);
    }

    public static async Task<IReadOnlyCollection<CompatibleOrder>> CalculateAsync(IReadOnlyList<SearchPair> pairs,
        string role, IRoutingService routing, CancellationToken ct)
    {
        if (pairs.Count == 0) return [];
        var results = new System.Collections.Concurrent.ConcurrentBag<CompatibleOrder>();
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(50));
        var first = pairs[0];
        var sharedOriginal = new Lazy<Task<double?>>(() => routing.DurationAsync(
            [new RoutePoint(first.StartLatitude, first.StartLongitude), new RoutePoint(first.EndLatitude, first.EndLongitude)], deadline.Token));
        try
        {
            await Parallel.ForEachAsync(pairs, new ParallelOptions { MaxDegreeOfParallelism = 4, CancellationToken = deadline.Token }, async (pair, token) =>
            {
                var start = new RoutePoint(pair.StartLatitude, pair.StartLongitude);
                var end = new RoutePoint(pair.EndLatitude, pair.EndLongitude);
                var pickup = new RoutePoint(pair.ReceivingLatitude, pair.ReceivingLongitude);
                var destination = new RoutePoint(pair.DestinationLatitude, pair.DestinationLongitude);
                var original = role == "Deliverer" ? await sharedOriginal.Value : await routing.DurationAsync([start, end], token);
                if (original is null) throw new RoutingException(422, "original_route_unavailable");
                var delivery = await routing.DurationAsync([start, pickup, destination, end], token);
                if (delivery is null) return;
                var detour = delivery.Value - original.Value;
                if (detour < 0) throw new RoutingException(502, "negative_detour");
                results.Add(new CompatibleOrder(pair, new SearchCompatibility(original.Value, delivery.Value, detour)));
            });
        }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested) { throw new RoutingException(504, "routing_timeout"); }
        return results;
    }

    public static CompatibleOrderPage Paginate(IEnumerable<CompatibleOrder> results, string role, int page, int pageSize)
    {
        var ordered = results.OrderBy(x => x.Compatibility.DetourSeconds)
            .ThenByDescending(x => role == "Deliverer" ? x.Order.DeliveryRequesterIntentId : x.Order.DelivererIntentId)
            .Skip((page - 1) * pageSize).Take(pageSize + 1).ToList();
        return new CompatibleOrderPage(ordered.Take(pageSize).ToList(), page, pageSize, ordered.Count > pageSize);
    }

    private async Task<List<long>> CandidateIdsAsync(long actor, string role, OrderContextSearchRequest request, long? targetId, CancellationToken ct)
    {
        var connection = db.Database.GetDbConnection();
        var close = connection.State != ConnectionState.Open;
        if (close) await db.Database.OpenConnectionAsync(ct);
        try
        {
            await using var command = connection.CreateCommand();
            command.CommandText = "dbo.SearchCompatibleOrders";
            command.CommandType = CommandType.StoredProcedure;
            command.Parameters.Add(new SqlParameter("@ActorUserId", SqlDbType.BigInt) { Value = actor });
            command.Parameters.Add(new SqlParameter("@InitiatorRoleCode", SqlDbType.VarChar, 64) { Value = role });
            command.Parameters.Add(new SqlParameter("@InitiatorOrderId", SqlDbType.BigInt) { Value = request.InitiatorOrderId });
            foreach (var (name, value) in new[] { ("@UseWeight", request.UseWeight), ("@UseLength", request.UseLength),
                ("@UseDepth", request.UseDepth), ("@UseHeight", request.UseHeight), ("@UsePrice", request.UsePrice), ("@UseGeography", true) })
                command.Parameters.Add(new SqlParameter(name, SqlDbType.Bit) { Value = value });
            command.Parameters.Add(new SqlParameter("@MaxExtraDistanceMeters", SqlDbType.Float) { Value = 25000d });
            command.Parameters.Add(new SqlParameter("@DepartureFromUtc", SqlDbType.DateTime2) { Scale = 7, Value = DBNull.Value });
            command.Parameters.Add(new SqlParameter("@DepartureToUtc", SqlDbType.DateTime2) { Scale = 7, Value = DBNull.Value });
            var ids = new List<long>();
            await using var reader = await command.ExecuteReaderAsync(ct);
            var ordinal = reader.GetOrdinal("targetOrderId");
            while (await reader.ReadAsync(ct))
            {
                var id = reader.GetInt64(ordinal);
                if (targetId.HasValue && id != targetId.Value) continue;
                ids.Add(id);
                if (ids.Count > CandidateLimit) throw new SearchCapacityException();
            }
            return ids;
        }
        finally { if (close) await db.Database.CloseConnectionAsync(); }
    }

    private async Task<List<SearchPair>> ReadPairsAsync(long actor, string role, long ownId, List<long> ids, CancellationToken ct)
    {
        var idJson = JsonSerializer.Serialize(ids);
        var deliverer = role == "Deliverer";
        var pairs = await db.Database.SqlQuery<SearchPair>($"""
            SELECT d.delivererIntentId, d.authorDelivererUserId, r.deliveryRequesterIntentId,
              r.authorDeliveryRequesterUserId, r.deliveryRequesterShipmentId,
              d.startingCoordinates.Lat AS startLatitude, d.startingCoordinates.Long AS startLongitude,
              d.endCoordinates.Lat AS endLatitude, d.endCoordinates.Long AS endLongitude,
              r.receivingCoordinates.Lat AS receivingLatitude, r.receivingCoordinates.Long AS receivingLongitude,
              r.destinationCoordinates.Lat AS destinationLatitude, r.destinationCoordinates.Long AS destinationLongitude,
              d.departureTimeAtUtc, CASE WHEN {deliverer} = 1 THEN r.createdAtUtc ELSE d.createdAtUtc END AS targetCreatedAtUtc,
              d.availableMaxWeight, d.availableMaxLength, d.availableMaxDepth, d.availableMaxHeight,
              d.minRewardReceived, d.maxRewardReceived, r.minPriceWithoutCommission, r.maxPriceWithoutCommission,
              r.shipmentName, r.shipmentDescription, r.shipmentWeight, r.shipmentLength, r.shipmentDepth, r.shipmentHeight,
              p.givenName AS authorGivenName, p.familyName AS authorFamilyName, p.averageRating AS authorAverageRating,
              p.reviewCount AS authorReviewCount, p.isVerified AS authorIsVerified
            FROM dbo.vDelivererIntentDetails d CROSS JOIN dbo.vDeliveryRequesterIntentDetails r
            JOIN OPENJSON({idJson}) WITH (id bigint '$') ids ON ids.id = CASE WHEN {deliverer} = 1 THEN r.deliveryRequesterIntentId ELSE d.delivererIntentId END
            JOIN dbo.vUserPublicProfile p ON p.userId = CASE WHEN {deliverer} = 1 THEN r.authorDeliveryRequesterUserId ELSE d.authorDelivererUserId END
                AND p.roleCode = CASE WHEN {deliverer} = 1 THEN 'DeliveryRequester' ELSE 'Deliverer' END AND p.isAvailable = 1
            WHERE d.authorDelivererUserId <> r.authorDeliveryRequesterUserId
              AND (({deliverer} = 1 AND d.delivererIntentId = {ownId} AND d.authorDelivererUserId = {actor}
                    AND d.isAvailableAsInitiator = 1 AND r.isAvailableAsTarget = 1)
                OR ({deliverer} = 0 AND r.deliveryRequesterIntentId = {ownId} AND r.authorDeliveryRequesterUserId = {actor}
                    AND r.isAvailableAsInitiator = 1 AND d.isAvailableAsTarget = 1))
            """).ToListAsync(ct);
        foreach (var pair in pairs)
        {
            pair.DepartureTimeAtUtc = DateTime.SpecifyKind(pair.DepartureTimeAtUtc, DateTimeKind.Utc);
            pair.TargetCreatedAtUtc = DateTime.SpecifyKind(pair.TargetCreatedAtUtc, DateTimeKind.Utc);
        }
        return pairs;
    }
}
