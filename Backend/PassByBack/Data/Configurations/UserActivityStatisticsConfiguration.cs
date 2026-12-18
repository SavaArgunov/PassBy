using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class UserActivityStatisticsConfiguration : IEntityTypeConfiguration<UserActivityStatistics>
{
    public void Configure(EntityTypeBuilder<UserActivityStatistics> entity)
    {
        entity.HasNoKey();
        entity.ToView("vUserActivityStatistics", "dbo");
        entity.Property(x => x.RoleCode).HasColumnType("varchar(64)");
        entity.Property(x => x.MostPopularRoleCode).HasColumnType("varchar(17)");
        entity.Property(x => x.DealSuccessRatePercent).HasPrecision(5, 2);
        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
