using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class DealParticipantDetailsConfiguration : IEntityTypeConfiguration<DealParticipantDetails>
{
    public void Configure(EntityTypeBuilder<DealParticipantDetails> entity)
    {
        entity.HasNoKey();
        entity.ToView("vDealParticipantDetails", "dbo");
        entity.Property(x => x.ParticipantRoleCode).HasColumnType("varchar(64)");
        entity.Property(x => x.ParticipantStatusCode).HasColumnType("varchar(64)");
        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
