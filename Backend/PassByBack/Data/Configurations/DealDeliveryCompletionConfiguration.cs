using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class DealDeliveryCompletionConfiguration
    : IEntityTypeConfiguration<DealDeliveryCompletion>
{
    public void Configure(EntityTypeBuilder<DealDeliveryCompletion> entity)
    {
        var nullableUtc = new ValueConverter<DateTime?, DateTime?>(
            value => value,
            value => value.HasValue ? DateTime.SpecifyKind(value.Value, DateTimeKind.Utc) : null);

        entity.HasNoKey();
        entity.ToView("vDealDeliveryCompletion", "dbo");

        entity.Property(x => x.DealExecutionStatusCode).HasColumnType("varchar(64)");
        entity.Property(x => x.CompletionStatusCode).HasColumnType("varchar(25)");
        entity.Property(x => x.DelivererConfirmedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.DeliveryRequesterConfirmedAtUtc).HasConversion(nullableUtc);
        entity.Property(x => x.CompletedAtUtc).HasConversion(nullableUtc);

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
