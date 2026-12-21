using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

public sealed class DealPhoneParticipantDetailsConfiguration : IEntityTypeConfiguration<DealPhoneParticipantDetails>
{
    public void Configure(EntityTypeBuilder<DealPhoneParticipantDetails> entity)
    {
        entity.HasNoKey();
        entity.ToView("vDealPhoneParticipantDetails", "dbo");
        entity.Property(x => x.ParticipantStatusCode).HasColumnType("varchar(64)");
        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}
