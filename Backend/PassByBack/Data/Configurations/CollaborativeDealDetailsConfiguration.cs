using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class CollaborativeDealDetailsConfiguration
    : IEntityTypeConfiguration<CollaborativeDealDetails>
{
    public void Configure(EntityTypeBuilder<CollaborativeDealDetails> entity)
    {
        var utc = new ValueConverter<DateTime, DateTime>(
            value => value,
            value => DateTime.SpecifyKind(value, DateTimeKind.Utc));

        var nullableUtc = new ValueConverter<DateTime?, DateTime?>(
            value => value,
            value => value.HasValue
                ? DateTime.SpecifyKind(value.Value, DateTimeKind.Utc)
                : null);

        entity.HasNoKey();
        entity.ToView("vCollaborativeDealDetails", "dbo");

        entity.Property(x => x.ReceivingCoordinates).HasColumnType("geography");
        entity.Property(x => x.DestinationCoordinates).HasColumnType("geography");
        entity.Property(x => x.FinalPriceWithoutCommission).HasPrecision(18, 2);
        entity.Property(x => x.RelevantCommissionRate).HasPrecision(9, 6);
        entity.Property(x => x.CommissionAmount).HasPrecision(18, 2);
        entity.Property(x => x.FinalPriceWithCommission).HasPrecision(18, 2);
        entity.Property(x => x.Currency).HasColumnType("char(3)");
        entity.Property(x => x.DealExecutionStatusCode).HasColumnType("varchar(64)");
        entity.Property(x => x.SenderParticipantStatusCode).HasColumnType("varchar(64)");
        entity.Property(x => x.ReceiverParticipantStatusCode).HasColumnType("varchar(64)");
        entity.Property(x => x.NextPaymentOperationCode).HasColumnType("varchar(64)");

        entity.Property(x => x.CreatedAtUtc).HasConversion(utc);
        entity.Property(x => x.LastProposedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.AgreedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.HandoverConfirmedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.DeliveryConfirmedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.CancelledAtUtc).HasConversion(nullableUtc);

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
