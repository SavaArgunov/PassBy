using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class UserPublicProfileConfiguration : IEntityTypeConfiguration<UserPublicProfile>
{
    public void Configure(EntityTypeBuilder<UserPublicProfile> entity)
    {
        entity.HasNoKey();
        entity.ToView("vUserPublicProfile", "dbo");
        entity.Property(x => x.RoleCode).HasColumnType("varchar(64)");
        entity.Property(x => x.GivenName).HasMaxLength(200);
        entity.Property(x => x.FamilyName).HasMaxLength(200);
        entity.Property(x => x.AverageRating).HasPrecision(4, 2);
        entity.Property(x => x.RegisteredAtUtc).HasColumnType("datetime2(7)")
            .HasConversion(value => value, value => DateTime.SpecifyKind(value, DateTimeKind.Utc));

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
