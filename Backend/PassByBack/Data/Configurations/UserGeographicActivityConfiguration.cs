using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class UserGeographicActivityConfiguration : IEntityTypeConfiguration<UserGeographicActivity>
{
    public void Configure(EntityTypeBuilder<UserGeographicActivity> entity)
    {
        entity.HasNoKey();
        entity.ToView("vUserGeographicActivity", "dbo");
        entity.Property(x => x.RoleCode).HasColumnType("varchar(64)");
        entity.Property(x => x.Latitude).HasPrecision(9, 2);
        entity.Property(x => x.Longitude).HasPrecision(9, 2);
        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
