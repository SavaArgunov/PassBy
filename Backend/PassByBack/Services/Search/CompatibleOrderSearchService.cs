using System.Data;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.Extensions.Options;
using PassByBack.Data;
using PassByBack.Models.DelivererOrders;
using PassByBack.Models.Search;
using PassByBack.Models.Views;
using PassByBack.Services.Routing;
using static PassByBack.Data.StoredProcedureExtensions;

namespace PassByBack.Services.Search;

/// <summary>Пошук відхилено через стан даних або параметри (а не збій сервера).</summary>
public sealed class CompatibleSearchRejectedException(int statusCode, string message) : Exception(message)
{
    public int StatusCode { get; } = statusCode;
}

/// <summary>
/// Пошукові критерії, сформовані з обраного замовлення ініціатора. Значення габаритів, цін і маршруту
/// процедура dbo.SearchCompatibleOrders бере безпосередньо з цього замовлення; тут зберігається лише те,
/// які параметри враховувати.
/// </summary>
public sealed record CompatibleSearchContext(
    string InitiatorRoleCode,
    long InitiatorOrderId,
    long ActorUserId,
    bool UseWeight,
    bool UseLength,
    bool UseDepth,
    bool UseHeight,
    bool UsePrice,
    bool UseRoute,
    double MaxExtraDistanceMeters,
    double? MaxExtraDurationSeconds,
    DateTime? DepartureFromUtc,
    DateTime? DepartureToUtc,
    GeoPoint OrderFrom,
    GeoPoint OrderTo)
{
    public const double DefaultMaxExtraDistanceMeters = 25000;

    public static CompatibleSearchContext Create(
        string roleCode, long orderId, long actorUserId, CompatibleSearchOptions options,
        DateTimeOffset? departureFrom, DateTimeOffset? departureTo, GeoPoint orderFrom, GeoPoint orderTo) => new(
        roleCode, orderId, actorUserId,
        options.UseWeight ?? true,
        options.UseLength ?? true,
        options.UseDepth ?? true,
        options.UseHeight ?? true,
        options.UsePrice ?? true,
        options.UseRoute ?? true,
        options.MaxExtraDistanceMeters ?? DefaultMaxExtraDistanceMeters,
        options.MaxExtraTimeMinutes is { } minutes ? minutes * 60 : null,
        departureFrom?.UtcDateTime,
        departureTo?.UtcDateTime,
        orderFrom, orderTo);

    public SearchContextResponse ToResponse() => new(
        InitiatorOrderId, UseWeight, UseLength, UseDepth, UseHeight, UsePrice, UseRoute,
        UseRoute ? MaxExtraDistanceMeters : null,
        UseRoute ? MaxExtraDurationSeconds / 60 : null,
        DepartureFromUtc, DepartureToUtc);
}

public sealed class CompatibleOrderSearchService(
    AppDbContext db,
    RouteIncompatibilityCalculator calculator,
    IOptions<RoutingOptions> routingOptions)
{
    private const string DelivererRole = "Deliverer";
    private const string RequesterRole = "DeliveryRequester";

    /// <summary>Замовник шукає замовлення кур'єрів за своїм замовленням; null — замовлення не знайдено.</summary>
    public async Task<DelivererOrderSearchPage?> SearchDelivererOrdersAsync(
        long userId, DelivererOrderSearchRequest request, int page, int pageSize, CancellationToken ct)
    {
        var orderId = request.RequesterOrderId!.Value;
        var own = await db.DeliveryRequesterIntentDetails.AsNoTracking()
            .FirstOrDefaultAsync(x => x.DeliveryRequesterIntentId == orderId &&
                                      x.AuthorDeliveryRequesterUserId == userId, ct);
        if (own is null)
        {
            return null;
        }

        var context = CompatibleSearchContext.Create(
            RequesterRole, orderId, userId, request, request.DepartureFrom, request.DepartureTo,
            ToGeoPoint(own.ReceivingCoordinates), ToGeoPoint(own.DestinationCoordinates));

        var ranked = await RankAsync<DelivererIntentDetails>(
            context, page, pageSize,
            async (ids, token) => await db.DelivererIntentDetails.AsNoTracking()
                .Where(x => ids.Contains(x.DelivererIntentId)).ToListAsync(token),
            x => x.DelivererIntentId,
            x => new PointPair(ToGeoPoint(x.StartingCoordinates), ToGeoPoint(x.EndCoordinates)),
            ct);

        var items = ranked.Items.Select(x => new DelivererOrderSearchResponse(
            x.Order.DelivererIntentId,
            x.Order.AuthorDelivererUserId,
            x.Order.StartingCoordinates.Y,
            x.Order.StartingCoordinates.X,
            x.Order.EndCoordinates.Y,
            x.Order.EndCoordinates.X,
            DateTime.SpecifyKind(x.Order.DepartureTimeAtUtc, DateTimeKind.Utc),
            x.Order.AvailableMaxWeight,
            x.Order.AvailableMaxLength,
            x.Order.AvailableMaxDepth,
            x.Order.AvailableMaxHeight,
            x.Order.MinRewardReceived,
            x.Order.MaxRewardReceived,
            x.Route)).ToList();

        return new DelivererOrderSearchPage(items, page, pageSize, ranked.HasMore, context.ToResponse());
    }

    /// <summary>Кур'єр шукає замовлення замовників за своїм замовленням; null — замовлення не знайдено.</summary>
    public async Task<RequesterOrderSearchPage?> SearchRequesterOrdersAsync(
        long userId, RequesterOrderSearchRequest request, int page, int pageSize, CancellationToken ct)
    {
        var orderId = request.DelivererOrderId!.Value;
        var own = await db.DelivererIntentDetails.AsNoTracking()
            .FirstOrDefaultAsync(x => x.DelivererIntentId == orderId && x.AuthorDelivererUserId == userId, ct);
        if (own is null)
        {
            return null;
        }

        var context = CompatibleSearchContext.Create(
            DelivererRole, orderId, userId, request, null, null,
            ToGeoPoint(own.StartingCoordinates), ToGeoPoint(own.EndCoordinates));

        var ranked = await RankAsync<DeliveryRequesterIntentDetails>(
            context, page, pageSize,
            async (ids, token) => await db.DeliveryRequesterIntentDetails.AsNoTracking()
                .Where(x => ids.Contains(x.DeliveryRequesterIntentId)).ToListAsync(token),
            x => x.DeliveryRequesterIntentId,
            x => new PointPair(ToGeoPoint(x.ReceivingCoordinates), ToGeoPoint(x.DestinationCoordinates)),
            ct);

        var items = ranked.Items.Select(x => new RequesterOrderSearchResponse(
            x.Order.DeliveryRequesterIntentId,
            x.Order.AuthorDeliveryRequesterUserId,
            x.Order.ReceivingCoordinates.Y,
            x.Order.ReceivingCoordinates.X,
            x.Order.DestinationCoordinates.Y,
            x.Order.DestinationCoordinates.X,
            x.Order.ShipmentName,
            x.Order.ShipmentDescription,
            x.Order.ShipmentWeight,
            x.Order.ShipmentLength,
            x.Order.ShipmentDepth,
            x.Order.ShipmentHeight,
            x.Order.MinPriceWithoutCommission,
            x.Order.MaxPriceWithoutCommission,
            DateTime.SpecifyKind(x.Order.CreatedAtUtc, DateTimeKind.Utc),
            x.Route)).ToList();

        return new RequesterOrderSearchPage(items, page, pageSize, ranked.HasMore, context.ToResponse());
    }

    /// <summary>Початок і кінець замовлення: у кур'єра — A/D, у замовника — B/C.</summary>
    private readonly record struct PointPair(GeoPoint From, GeoPoint To);

    private sealed record Ranked<T>(IReadOnlyList<(T Order, RouteCompatibilityResponse? Route)> Items, bool HasMore);

    /// <summary>
    /// Комбінований пошук: параметричний і геодезичний відбір виконує БД, далі найближчі кандидати
    /// уточнюються дорожнім часом, сортуються за вагою несумісності й нарізаються на сторінки.
    /// </summary>
    private async Task<Ranked<T>> RankAsync<T>(
        CompatibleSearchContext context, int page, int pageSize,
        Func<IReadOnlyCollection<long>, CancellationToken, Task<List<T>>> loadTargets,
        Func<T, long> idOf,
        Func<T, PointPair> pointsOf,
        CancellationToken ct)
    {
        var candidates = await FindCandidatesAsync(context, ct);
        var skip = (page - 1) * pageSize;

        if (!context.UseRoute)
        {
            // Без маршрутного критерію порядок лишається таким, як у БД (за геодезичною оцінкою, потім за id).
            var pageIds = candidates.Skip(skip).Take(pageSize + 1).ToList();
            var loaded = (await loadTargets(pageIds, ct)).ToDictionary(idOf);
            var ordered = pageIds.Where(loaded.ContainsKey).Select(id => (loaded[id], (RouteCompatibilityResponse?)null)).ToList();
            return new Ranked<T>(ordered.Take(pageSize).ToList(), pageIds.Count > pageSize);
        }

        var pool = candidates.Take(Math.Max(1, routingOptions.Value.MaxCandidates)).ToList();
        var targets = (await loadTargets(pool, ct)).ToDictionary(idOf);

        // Кожен випадок самодостатній: маршрут кур'єра A→D і посилка B→C (одна зі сторін — власне замовлення).
        var cases = pool.Where(targets.ContainsKey).Select(id =>
        {
            var target = pointsOf(targets[id]);
            return context.InitiatorRoleCode == DelivererRole
                ? new RouteCase(id, context.OrderFrom, context.OrderTo, target.From, target.To)
                : new RouteCase(id, target.From, target.To, context.OrderFrom, context.OrderTo);
        }).ToList();
        var routes = await calculator.CalculateAsync(cases, ct);

        var maxExtra = context.MaxExtraDurationSeconds;
        var position = pool.Select((id, index) => (id, index)).ToDictionary(x => x.id, x => x.index);
        var sorted = routes
            .Where(x => maxExtra is null || x.Value.Weight <= maxExtra)
            .OrderBy(x => x.Value.Weight)
            .ThenBy(x => position[x.Key])
            .Skip(skip)
            .Take(pageSize + 1)
            .ToList();

        var items = sorted.Take(pageSize)
            .Select(x => (targets[x.Key], (RouteCompatibilityResponse?)new RouteCompatibilityResponse(
                x.Value.Weight, x.Value.ExtraDistanceMeters,
                x.Value.OriginalDurationSeconds, x.Value.WithParcelDurationSeconds)))
            .ToList();
        return new Ranked<T>(items, sorted.Count > pageSize);
    }

    /// <summary>Виконує dbo.SearchCompatibleOrders і повертає id цільових замовлень у порядку процедури.</summary>
    private async Task<List<long>> FindCandidatesAsync(CompatibleSearchContext context, CancellationToken ct)
    {
        var connection = db.Database.GetDbConnection();
        var shouldClose = connection.State != ConnectionState.Open;
        if (shouldClose)
        {
            await db.Database.OpenConnectionAsync(ct);
        }

        try
        {
            await using var command = connection.CreateCommand();
            command.CommandText = "dbo.SearchCompatibleOrders";
            command.CommandType = CommandType.StoredProcedure;
            command.Transaction = db.Database.CurrentTransaction?.GetDbTransaction();
            command.Parameters.Add(BigIntParameter("@ActorUserId", context.ActorUserId));
            command.Parameters.Add(VarCharParameter("@InitiatorRoleCode", context.InitiatorRoleCode, 64));
            command.Parameters.Add(BigIntParameter("@InitiatorOrderId", context.InitiatorOrderId));
            command.Parameters.Add(BitParameter("@UseWeight", context.UseWeight));
            command.Parameters.Add(BitParameter("@UseLength", context.UseLength));
            command.Parameters.Add(BitParameter("@UseDepth", context.UseDepth));
            command.Parameters.Add(BitParameter("@UseHeight", context.UseHeight));
            command.Parameters.Add(BitParameter("@UsePrice", context.UsePrice));
            command.Parameters.Add(BitParameter("@UseGeography", context.UseRoute));
            command.Parameters.Add(FloatParameter("@MaxExtraDistanceMeters", context.MaxExtraDistanceMeters));
            command.Parameters.Add(DateTimeParameter("@DepartureFromUtc", context.DepartureFromUtc));
            command.Parameters.Add(DateTimeParameter("@DepartureToUtc", context.DepartureToUtc));

            var result = new List<long>();
            await using var reader = await command.ExecuteReaderAsync(ct);
            var idColumn = reader.GetOrdinal("targetOrderId");
            while (await reader.ReadAsync(ct))
            {
                result.Add(reader.GetInt64(idColumn));
            }

            return result;
        }
        catch (SqlException ex) when (ex.Number is >= 53503 and <= 53509)
        {
            throw new CompatibleSearchRejectedException(ex.Number <= 53506 ? 400 : 409, ex.Message);
        }
        finally
        {
            if (shouldClose)
            {
                await db.Database.CloseConnectionAsync();
            }
        }
    }

    private static SqlParameter BitParameter(string name, bool value) =>
        new(name, SqlDbType.Bit) { Value = value };

    private static SqlParameter DateTimeParameter(string name, DateTime? value) =>
        new(name, SqlDbType.DateTime2) { Scale = 7, Value = (object?)value ?? DBNull.Value };

    private static GeoPoint ToGeoPoint(NetTopologySuite.Geometries.Point point) => new(point.Y, point.X);
}
