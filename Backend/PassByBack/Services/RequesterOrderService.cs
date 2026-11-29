using System.Data;
using System.Data.Common;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using PassByBack.Data;
using PassByBack.Models.RequesterOrders;

namespace PassByBack.Services;

public sealed class RequesterOrderService(AppDbContext db)
{
    private readonly AppDbContext _db = db;

    public Task<IReadOnlyList<ShipmentResponse>> GetShipmentsAsync(long userId, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = """
                SELECT deliveryRequesterShipmentId, shipmentName, shipmentDescription,
                       shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight
                FROM dbo.DeliveryRequesterShipment
                WHERE ownerDeliveryRequesterUserId = @userId
                ORDER BY deliveryRequesterShipmentId DESC;
                """;
            Add(command, "@userId", DbType.Int64, userId);
            var result = new List<ShipmentResponse>();
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct)) result.Add(ReadShipment(reader));
            return (IReadOnlyList<ShipmentResponse>)result;
        }, ct);

    public Task<ShipmentResponse> CreateShipmentAsync(long userId, ShipmentRequest request, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = """
                INSERT INTO dbo.DeliveryRequesterShipment
                    (ownerDeliveryRequesterUserId, shipmentName, shipmentDescription,
                     shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight)
                VALUES
                    (@userId, @name, @description, @weight, @length, @depth, @height);
                SELECT CAST(SCOPE_IDENTITY() AS BIGINT);
                """;
            Add(command, "@userId", DbType.Int64, userId);
            Add(command, "@name", DbType.String, request.Name.Trim(), 200);
            Add(command, "@description", DbType.String, (object?)request.Description?.Trim() ?? DBNull.Value, 2000);
            AddDecimal(command, "@weight", request.Weight!.Value, 12, 3);
            AddDecimal(command, "@length", request.Length!.Value, 12, 3);
            AddDecimal(command, "@depth", request.Depth!.Value, 12, 3);
            AddDecimal(command, "@height", request.Height!.Value, 12, 3);
            var id = Convert.ToInt64(await command.ExecuteScalarAsync(ct));
            return await ReadShipmentAsync(connection, userId, id, ct)
                ?? throw new InvalidOperationException("Created shipment could not be loaded.");
        }, ct);

    public Task<ShipmentResponse?> UpdateShipmentAsync(long userId, long id, ShipmentRequest request, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = """
                UPDATE dbo.DeliveryRequesterShipment
                SET shipmentName = @name, shipmentDescription = @description,
                    shipmentWeight = @weight, shipmentLength = @length,
                    shipmentDepth = @depth, shipmentHeight = @height
                WHERE deliveryRequesterShipmentId = @id
                  AND ownerDeliveryRequesterUserId = @userId;
                """;
            Add(command, "@id", DbType.Int64, id);
            Add(command, "@userId", DbType.Int64, userId);
            Add(command, "@name", DbType.String, request.Name.Trim(), 200);
            Add(command, "@description", DbType.String, (object?)request.Description?.Trim() ?? DBNull.Value, 2000);
            AddDecimal(command, "@weight", request.Weight!.Value, 12, 3);
            AddDecimal(command, "@length", request.Length!.Value, 12, 3);
            AddDecimal(command, "@depth", request.Depth!.Value, 12, 3);
            AddDecimal(command, "@height", request.Height!.Value, 12, 3);
            if (await command.ExecuteNonQueryAsync(ct) == 0) return null;
            return await ReadShipmentAsync(connection, userId, id, ct);
        }, ct);

    public Task<IReadOnlyList<RequesterOrderResponse>> GetOrdersAsync(long userId, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = OrderSelect + " WHERE authorDeliveryRequesterUserId = @userId ORDER BY createdAtUtc DESC, deliveryRequesterIntentId DESC;";
            Add(command, "@userId", DbType.Int64, userId);
            var result = new List<RequesterOrderResponse>();
            await using var reader = await command.ExecuteReaderAsync(ct);
            while (await reader.ReadAsync(ct)) result.Add(ReadOrder(reader));
            return (IReadOnlyList<RequesterOrderResponse>)result;
        }, ct);

    public Task<RequesterOrderResponse?> GetOrderAsync(long userId, long id, CancellationToken ct) =>
        WithConnection(connection => ReadOrderAsync(connection, userId, id, ct), ct);

    public async Task<RequesterOrderResponse> CreateOrderAsync(long userId, RequesterOrderRequest request, CancellationToken ct)
    {
        long id = await WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = "dbo.CreateDeliveryRequesterOrder";
            command.CommandType = CommandType.StoredProcedure;
            Add(command, "@AuthorDeliveryRequesterUserId", DbType.Int64, userId);
            Add(command, "@DeliveryRequesterShipmentId", DbType.Int64, request.ShipmentId!.Value);
            Add(command, "@ReceivingLatitude", DbType.Double, request.ReceivingLatitude!.Value);
            Add(command, "@ReceivingLongitude", DbType.Double, request.ReceivingLongitude!.Value);
            Add(command, "@DestinationLatitude", DbType.Double, request.DestinationLatitude!.Value);
            Add(command, "@DestinationLongitude", DbType.Double, request.DestinationLongitude!.Value);
            AddDecimal(command, "@MinPriceWithoutCommission", request.MinPriceWithoutCommission, 18, 2);
            AddDecimal(command, "@MaxPriceWithoutCommission", request.MaxPriceWithoutCommission, 18, 2);
            Add(command, "@SaveAsDraft", DbType.Boolean, request.SaveAsDraft);
            await using var reader = await command.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) throw new InvalidOperationException("Order creation returned no result.");
            return reader.GetInt64(reader.GetOrdinal("participantOrderId"));
        }, ct);

        return await GetOrderAsync(userId, id, ct)
            ?? throw new InvalidOperationException("Created order could not be loaded.");
    }

    public Task<RequesterOrderResponse?> UpdateOrderAsync(long userId, long id, RequesterOrderRequest request, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = """
                UPDATE dbo.DeliveryRequesterIntent
                SET receivingCoordinates = geography::Point(@receivingLatitude, @receivingLongitude, 4326),
                    destinationCoordinates = geography::Point(@destinationLatitude, @destinationLongitude, 4326),
                    deliveryRequesterShipmentId = @shipmentId,
                    minPriceWithoutCommission = @minPrice,
                    maxPriceWithoutCommission = @maxPrice
                WHERE deliveryRequesterIntentId = @id
                  AND authorDeliveryRequesterUserId = @userId
                  AND orderStatusCode IN ('Draft', 'Private');
                """;
            Add(command, "@id", DbType.Int64, id);
            Add(command, "@userId", DbType.Int64, userId);
            Add(command, "@shipmentId", DbType.Int64, request.ShipmentId!.Value);
            Add(command, "@receivingLatitude", DbType.Double, request.ReceivingLatitude!.Value);
            Add(command, "@receivingLongitude", DbType.Double, request.ReceivingLongitude!.Value);
            Add(command, "@destinationLatitude", DbType.Double, request.DestinationLatitude!.Value);
            Add(command, "@destinationLongitude", DbType.Double, request.DestinationLongitude!.Value);
            AddDecimal(command, "@minPrice", request.MinPriceWithoutCommission, 18, 2);
            AddDecimal(command, "@maxPrice", request.MaxPriceWithoutCommission, 18, 2);
            if (await command.ExecuteNonQueryAsync(ct) == 0) return null;
            return await ReadOrderAsync(connection, userId, id, ct);
        }, ct);

    public Task<RequesterOrderStatusResponse?> SetOrderStatusAsync(long userId, long id, string status, CancellationToken ct) =>
        WithConnection(async connection =>
        {
            await using var command = connection.CreateCommand();
            command.CommandText = "dbo.SetDeliveryRequesterOrderStatus";
            command.CommandType = CommandType.StoredProcedure;
            Add(command, "@OrderId", DbType.Int64, id);
            Add(command, "@ActorUserId", DbType.Int64, userId);
            Add(command, "@NewStatusCode", DbType.AnsiString, status, 64);
            await using var reader = await command.ExecuteReaderAsync(ct);
            if (!await reader.ReadAsync(ct)) return null;
            return new RequesterOrderStatusResponse(
                reader.GetInt64(reader.GetOrdinal("deliveryRequesterIntentId")),
                reader.GetString(reader.GetOrdinal("previousOrderStatusCode")),
                reader.GetString(reader.GetOrdinal("orderStatusCode")),
                reader.GetBoolean(reader.GetOrdinal("wasChanged")));
        }, ct);

    private const string OrderSelect = """
        SELECT deliveryRequesterIntentId, deliveryRequesterShipmentId,
               receivingCoordinates.Lat AS receivingLatitude,
               receivingCoordinates.Long AS receivingLongitude,
               destinationCoordinates.Lat AS destinationLatitude,
               destinationCoordinates.Long AS destinationLongitude,
               minPriceWithoutCommission, maxPriceWithoutCommission,
               createdAtUtc, orderStatusCode, shipmentName, shipmentDescription,
               shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight
        FROM dbo.vDeliveryRequesterIntentDetails
        """;

    private static ShipmentResponse ReadShipment(DbDataReader reader) => new(
        reader.GetInt64(0), reader.GetString(1), reader.IsDBNull(2) ? null : reader.GetString(2),
        reader.GetDecimal(3), reader.GetDecimal(4), reader.GetDecimal(5), reader.GetDecimal(6));

    private static RequesterOrderResponse ReadOrder(DbDataReader reader) => new(
        reader.GetInt64(0), reader.GetInt64(1), reader.GetDouble(2), reader.GetDouble(3),
        reader.GetDouble(4), reader.GetDouble(5), reader.IsDBNull(6) ? null : reader.GetDecimal(6),
        reader.IsDBNull(7) ? null : reader.GetDecimal(7), DateTime.SpecifyKind(reader.GetDateTime(8), DateTimeKind.Utc),
        reader.GetString(9), reader.GetString(10), reader.IsDBNull(11) ? null : reader.GetString(11),
        reader.GetDecimal(12), reader.GetDecimal(13), reader.GetDecimal(14), reader.GetDecimal(15));

    private static async Task<ShipmentResponse?> ReadShipmentAsync(DbConnection connection, long userId, long id, CancellationToken ct)
    {
        await using var command = connection.CreateCommand();
        command.CommandText = """
            SELECT deliveryRequesterShipmentId, shipmentName, shipmentDescription,
                   shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight
            FROM dbo.DeliveryRequesterShipment
            WHERE ownerDeliveryRequesterUserId = @userId AND deliveryRequesterShipmentId = @id;
            """;
        Add(command, "@userId", DbType.Int64, userId);
        Add(command, "@id", DbType.Int64, id);
        await using var reader = await command.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct) ? ReadShipment(reader) : null;
    }

    private static async Task<RequesterOrderResponse?> ReadOrderAsync(DbConnection connection, long userId, long id, CancellationToken ct)
    {
        await using var command = connection.CreateCommand();
        command.CommandText = OrderSelect + " WHERE authorDeliveryRequesterUserId = @userId AND deliveryRequesterIntentId = @id;";
        Add(command, "@userId", DbType.Int64, userId);
        Add(command, "@id", DbType.Int64, id);
        await using var reader = await command.ExecuteReaderAsync(ct);
        return await reader.ReadAsync(ct) ? ReadOrder(reader) : null;
    }

    private async Task<T> WithConnection<T>(Func<DbConnection, Task<T>> action, CancellationToken ct)
    {
        var connection = _db.Database.GetDbConnection();
        var close = connection.State != ConnectionState.Open;
        if (close) await _db.Database.OpenConnectionAsync(ct);
        try { return await action(connection); }
        finally { if (close) await _db.Database.CloseConnectionAsync(); }
    }

    private static DbParameter Add(DbCommand command, string name, DbType type, object value, int? size = null)
    {
        var parameter = command.CreateParameter();
        parameter.ParameterName = name;
        parameter.DbType = type;
        parameter.Value = value;
        if (size.HasValue) parameter.Size = size.Value;
        command.Parameters.Add(parameter);
        return parameter;
    }

    private static void AddDecimal(DbCommand command, string name, decimal? value, byte precision, byte scale)
    {
        var parameter = Add(command, name, DbType.Decimal, (object?)value ?? DBNull.Value);
        parameter.Precision = precision;
        parameter.Scale = scale;
    }
}
