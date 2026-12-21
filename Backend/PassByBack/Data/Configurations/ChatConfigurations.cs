using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Microsoft.EntityFrameworkCore.Storage.ValueConversion;
using PassByBack.Models.Views;

namespace PassByBack.Data.Configurations;

internal static class ChatConfigurationHelper
{
    public static void CamelCaseColumns<T>(EntityTypeBuilder<T> entity) where T : class
    {
        foreach (var property in entity.Metadata.GetProperties())
        {
            var name = property.Name;
            property.SetColumnName(char.ToLowerInvariant(name[0]) + name[1..]);
        }
    }
}

public sealed class InteractionContextDetailsConfiguration : IEntityTypeConfiguration<InteractionContextDetails>
{
    public void Configure(EntityTypeBuilder<InteractionContextDetails> entity)
    {
        entity.HasNoKey();
        entity.ToView("vInteractionContextDetails", "dbo");
        entity.Property(x => x.RequestInitiatorCode).HasColumnType("varchar(64)");
        entity.Property(x => x.InteractionStatusCode).HasColumnType("varchar(64)");
        ChatConfigurationHelper.CamelCaseColumns(entity);
    }
}

public sealed class InteractionParticipantDetailsConfiguration : IEntityTypeConfiguration<InteractionParticipantDetails>
{
    public void Configure(EntityTypeBuilder<InteractionParticipantDetails> entity)
    {
        entity.HasNoKey();
        entity.ToView("vInteractionParticipant", "dbo");
        entity.Property(x => x.ParticipantRoleCode).HasColumnType("varchar(64)");
        entity.Property(x => x.ParticipantStatusCode).HasColumnType("varchar(64)");
        entity.Property(x => x.InteractionParticipantRoleCode).HasColumnType("varchar(64)");
        ChatConfigurationHelper.CamelCaseColumns(entity);
    }
}

public sealed class UserMessageRowConfiguration : IEntityTypeConfiguration<UserMessageRow>
{
    public void Configure(EntityTypeBuilder<UserMessageRow> entity)
    {
        var utc = new ValueConverter<DateTime, DateTime>(
            value => value, value => DateTime.SpecifyKind(value, DateTimeKind.Utc));

        // Таблиця лише для читання: backend пише повідомлення виключно процедурою SendUserMessage.
        entity.HasKey(x => x.UserMessageId);
        entity.ToTable("UserMessage", "dbo", table => table.ExcludeFromMigrations());
        entity.Property(x => x.SentAtUtc).HasConversion(utc);
        ChatConfigurationHelper.CamelCaseColumns(entity);
    }
}
