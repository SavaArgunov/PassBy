using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public class DeliveryRequesterIntentDetailsConfiguration
    : IEntityTypeConfiguration<DeliveryRequesterIntentDetails>
{
    public void Configure(EntityTypeBuilder<DeliveryRequesterIntentDetails> entity)
    {
        entity.HasNoKey();

        entity.ToView("vDeliveryRequesterIntentDetails", "dbo");

        entity.Property(x => x.ReceivingCoordinates).HasColumnType("geography");
        entity.Property(x => x.DestinationCoordinates).HasColumnType("geography");

        entity.Property(x => x.MinPriceWithoutCommission).HasPrecision(18, 2);
        entity.Property(x => x.MaxPriceWithoutCommission).HasPrecision(18, 2);

        entity.Property(x => x.ShipmentWeight).HasPrecision(12, 3);
        entity.Property(x => x.ShipmentLength).HasPrecision(12, 3);
        entity.Property(x => x.ShipmentDepth).HasPrecision(12, 3);
        entity.Property(x => x.ShipmentHeight).HasPrecision(12, 3);

        entity.Property(x => x.OrderStatusCode).HasColumnType("varchar(64)");

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;

            property.SetColumnName(char.ToLowerInvariant(name[0]) + name.Substring(1));
        }
    }
}
