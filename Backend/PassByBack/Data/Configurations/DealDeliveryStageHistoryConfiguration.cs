using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class DealDeliveryStageHistoryConfiguration
    : IEntityTypeConfiguration<DealDeliveryStageHistory>
{
    public void Configure(EntityTypeBuilder<DealDeliveryStageHistory> entity)
    {
        entity.HasNoKey();
        entity.ToView("vDealDeliveryStageHistory", "dbo");

        entity.Property(x => x.DeliveryStageCode).HasColumnType("varchar(64)");
        entity.Property(x => x.PreviousDeliveryStageCode).HasColumnType("varchar(64)");
        entity.Property(x => x.ProblemReason).HasMaxLength(1000);
        entity.Property(x => x.ChangedAtUtc).HasConversion(new ValueConverter<DateTime, DateTime>(
            value => value,
            value => DateTime.SpecifyKind(value, DateTimeKind.Utc)));

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
