using System.Data;
using System.Data.Common;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

namespace PassByBack.Data;

public static class StoredProcedureExtensions
{
    /// <summary>
    /// Виконує збережену процедуру й зчитує перший рядок її результату.
    /// Бізнес-правила та переходи станів перевіряє сама процедура;
    /// її помилки (THROW 51xxx) повертаються як <see cref="SqlException"/>.
    /// </summary>
    public static async Task<T> ExecuteProcedureAsync<T>(
        this AppDbContext db,
        string procedureName,
        IEnumerable<SqlParameter> parameters,
        Func<DbDataReader, T> map,
        CancellationToken cancellationToken)
    {
        var connection = db.Database.GetDbConnection();
        var shouldClose = connection.State != ConnectionState.Open;

        if (shouldClose)
        {
            await db.Database.OpenConnectionAsync(cancellationToken);
        }

        try
        {
            await using var command = connection.CreateCommand();
            command.CommandText = procedureName;
            command.CommandType = CommandType.StoredProcedure;
            command.Transaction = db.Database.CurrentTransaction?.GetDbTransaction();

            foreach (var parameter in parameters)
            {
                command.Parameters.Add(parameter);
            }

            await using var reader = await command.ExecuteReaderAsync(cancellationToken);

            if (!await reader.ReadAsync(cancellationToken))
            {
                throw new InvalidOperationException($"{procedureName} returned no result.");
            }

            return map(reader);
        }
        finally
        {
            if (shouldClose)
            {
                await db.Database.CloseConnectionAsync();
            }
        }
    }

    public static SqlParameter BigIntParameter(string name, long? value) =>
        new(name, SqlDbType.BigInt) { Value = (object?)value ?? DBNull.Value };

    public static SqlParameter FloatParameter(string name, double value) =>
        new(name, SqlDbType.Float) { Value = value };

    public static SqlParameter DecimalParameter(string name, decimal value, byte precision, byte scale) =>
        new(name, SqlDbType.Decimal) { Precision = precision, Scale = scale, Value = value };

    public static SqlParameter VarCharParameter(string name, string? value, int size) =>
        new(name, SqlDbType.VarChar, size) { Value = (object?)value ?? DBNull.Value };

    public static SqlParameter NVarCharParameter(string name, string? value, int size) =>
        new(name, SqlDbType.NVarChar, size) { Value = (object?)value ?? DBNull.Value };

    public static SqlParameter VarBinaryParameter(string name, byte[]? value) =>
        new(name, SqlDbType.VarBinary, -1) { Value = (object?)value ?? DBNull.Value };
}
