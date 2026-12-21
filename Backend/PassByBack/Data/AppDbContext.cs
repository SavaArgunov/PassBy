
using Microsoft.EntityFrameworkCore;
using PassByBack.Data.Configurations;
using PassByBack.Models.Entities;
using PassByBack.Models.Views;

namespace PassByBack.Data;

public class AppDbContext : DbContext
{
    public AppDbContext(DbContextOptions<AppDbContext> options)
        : base(options)
    {
    }

    public DbSet<UserAccount> UserAccounts => Set<UserAccount>();
    public DbSet<PasswordCredential> PasswordCredentials => Set<PasswordCredential>();
    public DbSet<DeliveryRequester> DeliveryRequesters => Set<DeliveryRequester>();
    public DbSet<Deliverer> Deliverers => Set<Deliverer>();
    public DbSet<DelivererIntent> DelivererIntents
        => Set<DelivererIntent>();
    public DbSet<DelivererIntentDetails> DelivererIntentDetails
        => Set<DelivererIntentDetails>();
    public DbSet<DeliveryRequesterIntentDetails> DeliveryRequesterIntentDetails
        => Set<DeliveryRequesterIntentDetails>();
    public DbSet<CollaborativeDealDetails> CollaborativeDealDetails
        => Set<CollaborativeDealDetails>();
    public DbSet<DealPhoneParticipantDetails> DealPhoneParticipantDetails
        => Set<DealPhoneParticipantDetails>();
    public DbSet<InteractionContextDetails> InteractionContextDetails => Set<InteractionContextDetails>();
    public DbSet<InteractionParticipantDetails> InteractionParticipantDetails => Set<InteractionParticipantDetails>();
    public DbSet<UserMessageRow> UserMessages => Set<UserMessageRow>();
    public DbSet<DealParticipantDetails> DealParticipantDetails
        => Set<DealParticipantDetails>();
    public DbSet<UserActivityStatistics> UserActivityStatistics => Set<UserActivityStatistics>();
    public DbSet<UserGeographicActivity> UserGeographicActivity => Set<UserGeographicActivity>();
    public DbSet<UserPublicProfile> UserPublicProfiles => Set<UserPublicProfile>();
    public DbSet<UserReviewDetails> UserReviewDetails => Set<UserReviewDetails>();

    public DbSet<VerificationProvider> VerificationProviders => Set<VerificationProvider>();
    public DbSet<VerificationOutcome> VerificationOutcomes => Set<VerificationOutcome>();
    public DbSet<ValidatedDocument> ValidatedDocuments => Set<ValidatedDocument>();
    public DbSet<IdentityVerification> IdentityVerifications => Set<IdentityVerification>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);

        // Схему БД створюють SQL-скрипти з папки Database/ (без EF-міграцій).

        modelBuilder.Entity<UserAccount>(entity =>
        {
            // Тригер з міграції 2026-11-25 створює UserSettings.
            // EF не повинен використовувати OUTPUT без INTO для таблиці з тригером.
            entity.ToTable(table => table.HasTrigger("TR_UserAccount_CreateUserSettings"));

            entity.HasKey(x => x.UserId);

            entity.HasIndex(x => x.EmailAddress)
                .IsUnique();

            entity.HasIndex(x => x.CredentialId)
                .IsUnique();

            entity.Property(x => x.IsBlocked)
                .HasDefaultValue(false);

            // UserAccount.credentialId -> PasswordCredential.credentialId
            entity.HasOne(x => x.PasswordCredential)
                .WithOne()
                .HasForeignKey<UserAccount>(x => x.CredentialId)
                .OnDelete(DeleteBehavior.NoAction);
        });

        modelBuilder.Entity<DeliveryRequester>(entity =>
        {
            entity.HasKey(x => x.UserId);

            entity.HasOne(x => x.UserAccount)
                .WithOne(x => x.DeliveryRequester)
                .HasForeignKey<DeliveryRequester>(x => x.UserId)
                .OnDelete(DeleteBehavior.NoAction);
        });

        modelBuilder.Entity<Deliverer>(entity =>
        {
            entity.HasKey(x => x.UserId);

            entity.HasOne(x => x.UserAccount)
                .WithOne(x => x.Deliverer)
                .HasForeignKey<Deliverer>(x => x.UserId)
                .OnDelete(DeleteBehavior.NoAction);
        });

        modelBuilder.ConfigureVerification();
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }
}
