using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class UserReviewDetailsConfiguration : IEntityTypeConfiguration<UserReviewDetails>
{
    public void Configure(EntityTypeBuilder<UserReviewDetails> entity)
    {
        entity.HasNoKey();
        entity.ToView("vUserReviewDetails", "dbo");
        entity.Property(x => x.AuthorRoleCode).HasColumnType("varchar(17)");
        entity.Property(x => x.TargetRoleCode).HasColumnType("varchar(17)");
        entity.Property(x => x.Rating).HasColumnType("tinyint");
        entity.Property(x => x.Comment).HasMaxLength(2000);
        entity.Property(x => x.CreatedAtUtc).HasColumnType("datetime2(7)")
            .HasConversion(value => value, value => DateTime.SpecifyKind(value, DateTimeKind.Utc));

        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
