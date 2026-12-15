IF @@TRANCOUNT<>0 OR (@@OPTIONS & 2)<>0
    THROW 56000,N'Потрібна сесія без відкритої транзакції та IMPLICIT_TRANSACTIONS OFF.',1;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET QUOTED_IDENTIFIER ON;

DECLARE @phase nvarchar(256)=N'Передумови';
BEGIN TRY
BEGIN TRANSACTION;

IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND name<>N'master'
  AND is_read_only=0 AND state=0 AND compatibility_level>=150 AND collation_name=N'Latin1_General_100_CI_AS_SC_UTF8') OR NOT EXISTS (SELECT 1 FROM sys.database_principals p WHERE p.name=N'passby_backend'
        AND p.type IN ('S','U','E','X','G') AND p.principal_id<>1)
 OR EXISTS(SELECT 1 FROM sys.database_role_members WHERE member_principal_id=USER_ID(N'passby_backend'))
 OR EXISTS(SELECT 1 FROM sys.schemas WHERE principal_id=USER_ID(N'passby_backend'))
 OR EXISTS(SELECT 1 FROM sys.objects WHERE principal_id=USER_ID(N'passby_backend')) OR ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',N'CONTROL'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(N'dbo',N'SCHEMA',N'ALTER'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',N'VIEW DEFINITION'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(N'passby_backend',N'USER',N'IMPERSONATE'),0)<>1
 OR EXISTS (SELECT 1 FROM (VALUES (N'CREATE TABLE'),(N'CREATE PROCEDURE'),(N'CREATE VIEW')) p(permissionName)
    WHERE ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',p.permissionName),0)<>1)
   THROW 56001,N'Непридатна БД або контекст доступу. Переглянь Preflight.',1;

IF NOT EXISTS (SELECT 1 FROM sys.tables WHERE object_id=OBJECT_ID(N'dbo.CollaborativeDeal',N'U')
       AND temporal_type=2 AND history_table_id=OBJECT_ID(N'dbo.CollaborativeDealHistory',N'U'))
 OR NOT EXISTS (SELECT 1 FROM sys.tables WHERE object_id=OBJECT_ID(N'dbo.PaymentOperationAttempt',N'U') AND temporal_type=0)
 OR COL_LENGTH(N'dbo.CollaborativeDeal',N'collaborativeDealId')<>8
 OR COL_LENGTH(N'dbo.CollaborativeDeal',N'collaborativeDealId') IS NULL
 OR COL_LENGTH(N'dbo.CollaborativeDeal',N'interactionContextId') IS NULL
 OR COL_LENGTH(N'dbo.CollaborativeDeal',N'negotiationId') IS NOT NULL
 OR COL_LENGTH(N'dbo.PaymentOperationAttempt',N'collaborativeDealId') IS NULL
 OR NOT EXISTS (SELECT 1 FROM sys.foreign_key_columns f WHERE f.parent_object_id=OBJECT_ID(N'dbo.PaymentOperationAttempt')
     AND f.referenced_object_id=OBJECT_ID(N'dbo.CollaborativeDeal')
     AND COL_NAME(f.parent_object_id,f.parent_column_id)=N'collaborativeDealId'
     AND COL_NAME(f.referenced_object_id,f.referenced_column_id)=N'collaborativeDealId') OR EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'AcquireTrustedConnectionPairLock',N'AllowedProposedRole',N'AssertTrustedConnectionUsersEligible',N'ConfirmDealDeliveryStage',N'ConfirmUserPhoneNumber',N'ConnectionStatusCode',N'CreateDealParticipant',N'CreateIdentityVerification',N'CreateReviewToUser',N'CreateTrustedConnectionRequest',N'DealEditableFields',N'DealNegotiation',N'DealParticipant',N'DealParticipantSource',N'DealParticipantStatus',N'DealPhoneParticipant',N'DealPhoneParticipantStatus',N'DealRevision',N'DealRevisionChange',N'DeliverySecret',N'FindUserByConfirmedPhoneNumber',N'GetDealDeliverySecretForVerification',N'GetNextDealPaymentOperation',N'GetUserTrustedConnections',N'InteractionParticipantRole',N'MerchantAccount',N'ParticipantRole',N'PaymentOperationType',N'ProposeDealRevision',N'RespondDealPhoneParticipant',N'RespondTrustedConnectionRequest',N'ReviewToUser',N'SearchCompatibleOrders',N'SelectDealPaymentMethod',N'SelectedPaymentMethod',N'TR_CollaborativeDeal_ActiveTrustedConnections',N'TR_CollaborativeDeal_RequesterParticipant',N'TerminateTrustedConnection',N'TrustedConnection',N'TrustedConnectionRequest',N'WFPOperationAttempt',N'vDealDeliveryState',N'vDealParticipantDetails',N'vDealPaymentReversalDetails',N'vDealPaymentState',N'vDealPhoneParticipantDetails',N'vDealRepeatedPaymentOperations',N'vDealReviewEligibility',N'vDealRevisionDetails',N'vDealSelectedPaymentMethod',N'vDelivererPublicOrderDetails',N'vDeliveryRequesterPublicOrderDetails',N'vInteractionParticipant',N'vTrustedConnectionDetails',N'vUserActivityStatistics',N'vUserDealActivity',N'vUserGeographicActivity',N'vUserInteractionActivity',N'vUserOrderHistory',N'vUserPaymentMethodDetails',N'vUserPublicProfile',N'vUserReviewDetails',N'vUserRoleRating',N'vUserVerificationStatus',N'CK_UserAccount_ConfirmedPhoneFormat',N'CK_UserAccount_PhoneConfirmation'))
 OR EXISTS(SELECT 1 FROM (VALUES (N'UserAccount',N'UX_UserAccount_PhoneNumber'),(N'ValidatedDocument',N'IX_ValidatedDocument_User'),(N'IdentityVerification',N'IX_IdentityVerification_DocumentLatest'),(N'UserPaymentMethod',N'IX_UserPaymentMethod_User')) x(t,n) JOIN sys.indexes i ON i.object_id=OBJECT_ID(N'dbo.'+x.t) AND i.name=x.n)
 OR EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft') AND type<>'P')
   THROW 56002,N'Це не початковий стан Sprint 2 або є конфлікт імен.',1;

IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE referenced_object_id IN (OBJECT_ID(N'dbo.CollaborativeDeal'),OBJECT_ID(N'dbo.CollaborativeDealHistory'),OBJECT_ID(N'dbo.PaymentOperationAttempt'),OBJECT_ID(N'dbo.CreateCollaborativeDeal'),OBJECT_ID(N'dbo.UpdateCollaborativeDealDraft'))
            AND parent_object_id<>OBJECT_ID(N'dbo.PaymentOperationAttempt'))
 OR EXISTS (SELECT 1 FROM sys.sql_expression_dependencies d JOIN sys.objects o ON o.object_id=d.referencing_id
     WHERE o.object_id NOT IN (SELECT object_id FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'CollaborativeDeal',N'CollaborativeDealHistory',N'PaymentOperationAttempt'))
       AND NOT (o.type IN ('D','C','F','PK','UQ') AND o.parent_object_id IN (SELECT object_id FROM sys.tables WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'CollaborativeDeal',N'CollaborativeDealHistory',N'PaymentOperationAttempt')))
       AND (d.referenced_id IN (OBJECT_ID(N'dbo.CollaborativeDeal'),OBJECT_ID(N'dbo.CollaborativeDealHistory'),OBJECT_ID(N'dbo.PaymentOperationAttempt'),OBJECT_ID(N'dbo.CreateCollaborativeDeal'),OBJECT_ID(N'dbo.UpdateCollaborativeDealDraft')) OR (d.referenced_schema_name=N'dbo' AND d.referenced_entity_name IN (N'CollaborativeDeal',N'CollaborativeDealHistory',N'PaymentOperationAttempt',N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft')))
       AND (d.is_schema_bound_reference=1 OR SCHEMA_NAME(o.schema_id)<>N'dbo'
            OR o.name NOT IN (N'CreateDelivererOrder',N'CreateDeliveryRequesterOrder',N'SetDelivererOrderStatus',N'SetDeliveryRequesterOrderStatus',N'CreateInteractionContext',N'AcceptInteractionContext',N'RejectInteractionContext',N'CloseInteractionContext',N'SendUserMessage',N'AcquireInteractionIntentLocks',N'AcceptCollaborativeDeal',N'FailCollaborativeDeal',N'CompleteCollaborativeDeal',N'ConfirmDealHandover',N'ConfirmDealDelivery',N'CreatePaymentOperationAttempt',N'vCollaborativeDealDetails',N'vDelivererIntentDetails',N'vDeliveryRequesterIntentDetails',N'vInteractionContextDetails',N'TR_UserAccount_CreateUserSettings',N'TR_PricingPolicy_BlockInsertDelete',N'TR_DelivererIntent_ImmutableFinalStates',N'TR_DeliveryRequesterIntent_ImmutableFinalStates',N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft',N'TR_CollaborativeDeal_ImmutableFinalStates')
            OR d.referenced_entity_name IN (N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft') AND o.name NOT IN (N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft')))
 OR EXISTS (SELECT 1 FROM sys.triggers WHERE parent_id IN (OBJECT_ID(N'dbo.CollaborativeDeal'),OBJECT_ID(N'dbo.CollaborativeDealHistory'),OBJECT_ID(N'dbo.PaymentOperationAttempt'),OBJECT_ID(N'dbo.CreateCollaborativeDeal'),OBJECT_ID(N'dbo.UpdateCollaborativeDealDraft')) AND name<>N'TR_CollaborativeDeal_ImmutableFinalStates')
 OR EXISTS (SELECT 1 FROM sys.security_predicates p JOIN sys.security_policies s ON p.object_id=s.object_id
    WHERE s.is_enabled=1 AND p.target_object_id IN (OBJECT_ID(N'dbo.CollaborativeDeal'),OBJECT_ID(N'dbo.CollaborativeDealHistory'),OBJECT_ID(N'dbo.PaymentOperationAttempt'),OBJECT_ID(N'dbo.CreateCollaborativeDeal'),OBJECT_ID(N'dbo.UpdateCollaborativeDealDraft'),OBJECT_ID(N'dbo.UserAccount'),OBJECT_ID(N'dbo.DealExecutionStatus')))
 OR EXISTS (SELECT 1 FROM sys.triggers WHERE parent_id=OBJECT_ID(N'dbo.DealExecutionStatus') AND is_disabled=0)
 OR EXISTS (SELECT 1 FROM sys.crypt_properties WHERE class=1 AND major_id IN
    (SELECT object_id FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND type IN ('P','V','TR')))
   THROW 56003,N'Стороння залежність, підпис або фільтрація рядків. Заміна заборонена.',1;

-- Сигнатура кожної незамінної таблиці до №1. Колонки у фізичному порядку, без поточних IDENTITY.
DECLARE @base TABLE(t sysname PRIMARY KEY, h binary(32));
INSERT @base VALUES
  (N'AttemptStatus',0x21d79cff87a2bfb97bc4644ef8eb0577274d5895b35c65128123720d1e8ec720),
  (N'ChatAccessPolicy',0xd822ee7a84d52e39bca6db7c447f2d1b73c2fc33168abc49143082228d2d3b37),
  (N'ChatAccessPolicyHistory',0xd60c09270bf95487d5ad0a83afd7402dea1e12b382d51062b2bac30a09e0777c),
  (N'DealExecutionStatus',0xde523c15167d579b18aba0c8a7d8d35cd884a99f310cde063578581e7f0c68bc),
  (N'Deliverer',0xe61b70fe392fd019898937dad5bf3ee43d9dcd42d07fc2a145e338106b7ee776),
  (N'DelivererIntent',0x9a1237c1e870849f4219e0f3cf30ecbacb5aeafccb714490792fb5fa2d7907b2),
  (N'DelivererIntentHistory',0x15af5013d4484d71f111f1249f0ae934623af89e3ea7522ef1307db09d835fc1),
  (N'DeliveryRequester',0xe61b70fe392fd019898937dad5bf3ee43d9dcd42d07fc2a145e338106b7ee776),
  (N'DeliveryRequesterIntent',0xaad8029fcc0b161b2a7fed63eb6ef1bc35639971bf20dcd1398c0f08e10d99c8),
  (N'DeliveryRequesterIntentHistory',0xd40a134b73eb43e51fe31febed23ac2aa391aca4026be5bac1fbb1e19f4045a2),
  (N'DeliveryRequesterShipment',0x93c2b739bca3acef893ee03584649ef9123eccfafce6976bbf3e9d6cd314e9dc),
  (N'DeliveryRequesterShipmentHistory',0x1c5d0e727bda9def18e4aaded19375ef20a257c4a00c88b47b50cff2d24e76b3),
  (N'IDCardData',0xf3104c04c495d3c9d6c452555318c187aae1ab7d239cacab3d690386c86344d8),
  (N'IdentityVerification',0x171b1e303bccf7b8907bf9337e1fe0243e44f9a8c6bf1eb124873995e68a0dfe),
  (N'InteractionContext',0x4ae0a5c1ed99437da07c56b1ee40841eaf5b39109cb7bfb7a8ed488042f7ecfb),
  (N'InteractionStatus',0xf5311af11186743c92fd0ef574cbc024388dc59f7f455512a404f52a4c62a03b),
  (N'OrderStatus',0x52baf308ee42cc6bb870403d8d0fe7a8c256dcd9c64f7d8261df28772e431d1a),
  (N'PasswordCredential',0xc28cadcc1fda02562c9f7a4a9a11e0ceb7e029936fe15aea9e4a2481dc993f3f),
  (N'PricingPolicy',0x01150feb6c014ed93eedb3fc8730de1f1274ab11487bdc29c8da9cb2f92c357b),
  (N'PricingPolicyHistory',0xf361446da447eebef02133dc05c218e63a1d4a1c22b3d11709c3f04b35a48d0f),
  (N'RequestInitiator',0x4b05359e76bddb92865339426298d2458c1caf76c6e87e66aa8b9e9add35729a),
  (N'UserAccount',0x4c7acd6ddf5896092a5fe8694550ece1fee55d642e9cfa2b5a8c92c1e4246963),
  (N'UserMessage',0xc1751764578417b1c50a4cce1e18f3f993afbe42cf586c60ffe3626183f29448),
  (N'UserPaymentMethod',0xa592cae8d7c40fb1e0d9dbda805a159d5431042d6d68cd3ffad845e097ceae20),
  (N'UserSettings',0x31000161f266e2ef83ee2329252c3279d6686e85fa94c2d4037ee61ee4d7cfbc),
  (N'ValidatedDocument',0x9843ffc8418e98778ba5866b2821a635c77404afc53f00a4fc7d8f05a3acd235),
  (N'VerificationOutcome',0x55fc2cbfba63534a0bcd5b7bad7708cc0a3194234b853f0681b7aba07124c46f),
  (N'VerificationProvider',0x564ea2a624f2e57e428d3db3e4382d2e47477f4ccc16365f38833cc3d4463497);
DECLARE @different nvarchar(max);
SELECT @different=STRING_AGG(CONVERT(nvarchar(max),b.t),N', ') WITHIN GROUP (ORDER BY b.t)
FROM @base b OUTER APPLY (
  SELECT HASHBYTES('SHA2_256',STRING_AGG(CONVERT(nvarchar(max),
    CONCAT(c.name COLLATE DATABASE_DEFAULT,N':',TYPE_NAME(c.user_type_id) COLLATE DATABASE_DEFAULT,N':',c.max_length,N':',c.precision,N':',c.scale,N':',
     CONVERT(int,c.is_nullable),N':',CONVERT(int,c.is_identity),N':',ISNULL(c.collation_name,N'-') COLLATE DATABASE_DEFAULT,N':',
     CONVERT(int,c.is_computed),N':',CONVERT(int,c.is_hidden),N':',c.generated_always_type_desc COLLATE DATABASE_DEFAULT)),N'|')
     WITHIN GROUP (ORDER BY c.column_id)) AS h
  FROM sys.columns c WHERE c.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(b.t),N'U')
) z WHERE z.h IS NULL OR z.h<>b.h;
IF @different IS NOT NULL OR EXISTS (SELECT 1 FROM (VALUES (N'CreateDelivererOrder',N'P'),(N'CreateDeliveryRequesterOrder',N'P'),(N'SetDelivererOrderStatus',N'P'),(N'SetDeliveryRequesterOrderStatus',N'P'),(N'CreateInteractionContext',N'P'),(N'AcceptInteractionContext',N'P'),(N'RejectInteractionContext',N'P'),(N'CloseInteractionContext',N'P'),(N'SendUserMessage',N'P'),(N'AcquireInteractionIntentLocks',N'P'),(N'AcceptCollaborativeDeal',N'P'),(N'FailCollaborativeDeal',N'P'),(N'CompleteCollaborativeDeal',N'P'),(N'ConfirmDealHandover',N'P'),(N'ConfirmDealDelivery',N'P'),(N'CreatePaymentOperationAttempt',N'P'),(N'vCollaborativeDealDetails',N'V'),(N'vDelivererIntentDetails',N'V'),(N'vDeliveryRequesterIntentDetails',N'V'),(N'vInteractionContextDetails',N'V'),(N'TR_UserAccount_CreateUserSettings',N'TR'),(N'TR_PricingPolicy_BlockInsertDelete',N'TR'),(N'TR_DelivererIntent_ImmutableFinalStates',N'TR'),(N'TR_DeliveryRequesterIntent_ImmutableFinalStates',N'TR')) x(n,k)
 WHERE OBJECT_ID(N'dbo.'+x.n,x.k) IS NULL)
 OR EXISTS (SELECT 1 FROM (VALUES (N'ChatAccessPolicy',N'ChatAccessPolicyHistory'),(N'DelivererIntent',N'DelivererIntentHistory'),(N'DeliveryRequesterIntent',N'DeliveryRequesterIntentHistory'),(N'DeliveryRequesterShipment',N'DeliveryRequesterShipmentHistory'),(N'PricingPolicy',N'PricingPolicyHistory')) h(t,hist)
 WHERE NOT EXISTS (SELECT 1 FROM sys.tables WHERE object_id=OBJECT_ID(N'dbo.'+h.t) AND temporal_type=2 AND history_table_id=OBJECT_ID(N'dbo.'+h.hist)))
 OR EXISTS(SELECT 1 FROM @base b JOIN sys.tables t ON t.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(b.t))
      WHERE t.temporal_type<>1 AND NOT EXISTS(SELECT 1 FROM sys.indexes i WHERE i.object_id=t.object_id AND i.is_primary_key=1 AND i.is_disabled=0))
 OR NOT EXISTS (SELECT 1 FROM sys.indexes i WHERE i.object_id=OBJECT_ID(N'dbo.IdentityVerification')
      AND i.name=N'UX_IdentityVerification_Document_Request' AND i.is_unique=1 AND i.is_disabled=0 AND i.has_filter=1
      AND INDEX_COL(N'dbo.IdentityVerification',i.index_id,1)=N'documentId'
      AND INDEX_COL(N'dbo.IdentityVerification',i.index_id,2)=N'requestId'
      AND INDEX_COL(N'dbo.IdentityVerification',i.index_id,3) IS NULL)
 OR EXISTS (SELECT 1 FROM (VALUES (N'DelivererIntent',N'SIX_DelivererIntent_End'),(N'DelivererIntent',N'SIX_DelivererIntent_Starting'),(N'DeliveryRequesterIntent',N'SIX_DeliveryRequesterIntent_Destination'),(N'DeliveryRequesterIntent',N'SIX_DeliveryRequesterIntent_Receiving')) x(t,n)
      WHERE NOT EXISTS (SELECT 1 FROM sys.spatial_indexes i WHERE i.object_id=OBJECT_ID(N'dbo.'+x.t) AND i.name=x.n AND i.is_disabled=0))
 OR EXISTS(SELECT 1 FROM sys.foreign_keys WHERE schema_id=SCHEMA_ID(N'dbo') AND (is_disabled=1 OR is_not_trusted=1))
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE schema_id=SCHEMA_ID(N'dbo') AND (is_disabled=1 OR is_not_trusted=1))
   THROW 56004,N'Неповна чи змінена базова схема. Переглянь Preflight.',1;

-- Під час заміни не допускаємо запис між перевіркою порожності та DROP.
SET @phase=N'Цілісність даних і зупинка версіонування старої угоди';
EXEC sys.sp_executesql N'IF EXISTS (SELECT 1 FROM dbo.UserAccount WITH (TABLOCKX,HOLDLOCK) WHERE phoneNumber IS NOT NULL GROUP BY phoneNumber HAVING COUNT_BIG(*)>1)
 THROW 56005,N''Дублікати phoneNumber. Потрібне окреме рішення.'',1;
IF (SELECT COUNT_BIG(*) FROM dbo.OrderStatus WHERE orderStatusCode IN (N''Cancelled'',N''Draft'',N''Private'',N''Published''))<>4 OR
   (SELECT COUNT_BIG(*) FROM dbo.InteractionStatus WHERE interactionStatusCode IN (N''Mutual'',N''Rejected'',N''Unilateral''))<>3 OR
   (SELECT COUNT_BIG(*) FROM dbo.DealExecutionStatus WHERE dealExecutionStatusCode IN (N''AwaitingHandover'',N''AwaitingPayout'',N''Draft'',N''Failed'',N''Fulfilled'',N''InTransit''))<>6 OR
   (SELECT COUNT_BIG(*) FROM dbo.RequestInitiator WHERE requestInitiatorCode IN (N''Deliverer'',N''DeliveryRequester''))<>2 OR
   (SELECT COUNT_BIG(*) FROM dbo.AttemptStatus WHERE attemptStatusCode IN (N''CommunicationError'',N''ProviderPending'',N''ProviderRejected'',N''Succeeded''))<>4 OR
   (SELECT COUNT_BIG(*) FROM dbo.ChatAccessPolicy WHERE interactionStatusCode IN (N''Mutual'',N''Rejected'',N''Unilateral''))<>3 OR
   (SELECT COUNT_BIG(*) FROM dbo.PricingPolicy)<>1 OR
   NOT EXISTS (SELECT 1 FROM dbo.PricingPolicy WHERE commissionRate BETWEEN 0 AND 1) OR
   (SELECT COUNT_BIG(*) FROM dbo.VerificationOutcome WHERE verificationCode IN (N''DocumentExpired'',N''DocumentRevoked'',N''IdentityMismatch'',N''ProviderUnavailable'',N''Succeeded''))<>5 OR
   NOT EXISTS (SELECT 1 FROM dbo.VerificationProvider WHERE providerCode=''MockBank'' AND isEnabled=1)
 THROW 56006,N''Неповні довідники або недоступна політика.'',1;';
EXEC sys.sp_executesql N'IF EXISTS (SELECT 1 FROM dbo.CollaborativeDeal) OR
   EXISTS (SELECT 1 FROM dbo.CollaborativeDealHistory) OR
   EXISTS (SELECT 1 FROM dbo.PaymentOperationAttempt)
 THROW 56007,N''Є старі угоди, їхня історія чи платіжні спроби. Потрібне окреме перенесення.'',1;';
EXEC sys.sp_executesql N'ALTER TABLE dbo.CollaborativeDeal SET (SYSTEM_VERSIONING = OFF);';
EXEC sys.sp_executesql N'IF EXISTS (SELECT 1 FROM dbo.CollaborativeDeal WITH (TABLOCKX,HOLDLOCK)) OR
   EXISTS (SELECT 1 FROM dbo.CollaborativeDealHistory WITH (TABLOCKX,HOLDLOCK)) OR
   EXISTS (SELECT 1 FROM dbo.PaymentOperationAttempt WITH (TABLOCKX,HOLDLOCK))
 THROW 56008,N''Виявлено дані під блокуванням. Заміна заборонена.'',1;';
EXEC sys.sp_executesql N'DROP PROCEDURE IF EXISTS dbo.CreateCollaborativeDeal;
DROP PROCEDURE IF EXISTS dbo.UpdateCollaborativeDealDraft;
DROP TABLE dbo.PaymentOperationAttempt;
DROP TABLE dbo.CollaborativeDeal;
DROP TABLE dbo.CollaborativeDealHistory;';

-- №1, 27. Усі наявні акаунти зберігають телефон і одержують NULL у новій колонці.
SET @phase=N'Підтвердження телефону';
EXEC sys.sp_executesql N'ALTER TABLE dbo.UserAccount ADD phoneConfirmedAtUtc datetime2(7) NULL;';
EXEC sys.sp_executesql N'ALTER TABLE dbo.UserAccount WITH CHECK ADD CONSTRAINT CK_UserAccount_PhoneConfirmation
    CHECK (phoneConfirmedAtUtc IS NULL OR phoneNumber IS NOT NULL);
ALTER TABLE dbo.UserAccount
WITH CHECK

ADD CONSTRAINT CK_UserAccount_ConfirmedPhoneFormat

CHECK
(
    phoneConfirmedAtUtc IS NULL

    OR
    (
        phoneNumber IS NOT NULL

        AND DATALENGTH(phoneNumber)
            BETWEEN 6 AND 32

        AND DATALENGTH(phoneNumber) =
            LEN(phoneNumber) * 2

        AND LEFT(phoneNumber, 1) = N''+''

        AND SUBSTRING(phoneNumber, 2, 1)
            COLLATE Latin1_General_100_BIN2
            LIKE N''[1-9]''

        AND SUBSTRING(phoneNumber, 2, 32)
            COLLATE Latin1_General_100_BIN2
            NOT LIKE N''%[^0-9]%''
    )
);';

-- №1–6, 9–11. Створюються лише нові таблиці та фінальна звичайна CollaborativeDeal.

SET @phase=N'dbo.ConnectionStatusCode';
EXEC sys.sp_executesql N'CREATE TABLE dbo.ConnectionStatusCode
(
    connectionCode VARCHAR(64) NOT NULL,
    connectionDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_ConnectionStatusCode
        PRIMARY KEY (connectionCode)
);';

SET @phase=N'dbo.TrustedConnectionRequest';
EXEC sys.sp_executesql N'CREATE TABLE dbo.TrustedConnectionRequest
(
    requestId BIGINT IDENTITY(1,1) NOT NULL,

    createAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_TrustedConnectionRequest_CreateAtUtc
        DEFAULT SYSUTCDATETIME(),

    rejectedByUserId BIGINT NULL,
    senderUserId BIGINT NOT NULL,
    receiverUserId BIGINT NOT NULL,

    CONSTRAINT PK_TrustedConnectionRequest
        PRIMARY KEY (requestId),

    CONSTRAINT FK_TrustedConnectionRequest_Sender
        FOREIGN KEY (senderUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT FK_TrustedConnectionRequest_Receiver
        FOREIGN KEY (receiverUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT FK_TrustedConnectionRequest_RejectedBy
        FOREIGN KEY (rejectedByUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_TrustedConnectionRequest_DifferentUsers
        CHECK (senderUserId <> receiverUserId),

    CONSTRAINT CK_TrustedConnectionRequest_RejectedBy
        CHECK (
            rejectedByUserId IS NULL
            OR rejectedByUserId IN (
                senderUserId,
                receiverUserId
            )
        )
);';

SET @phase=N'dbo.TrustedConnection';
EXEC sys.sp_executesql N'CREATE TABLE dbo.TrustedConnection
(
    causedRequestId BIGINT NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_TrustedConnection_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    terminatedAtUtc DATETIME2(7) NULL,
    terminatedByUserId BIGINT NULL,

    CONSTRAINT PK_TrustedConnection
        PRIMARY KEY (causedRequestId),

    CONSTRAINT FK_TrustedConnection_CausedRequest
        FOREIGN KEY (causedRequestId)
        REFERENCES dbo.TrustedConnectionRequest (requestId),

    CONSTRAINT FK_TrustedConnection_TerminatedBy
        FOREIGN KEY (terminatedByUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_TrustedConnection_TerminationConsistency
        CHECK (
            (
                terminatedAtUtc IS NULL
                AND terminatedByUserId IS NULL
            )
            OR
            (
                terminatedAtUtc IS NOT NULL
                AND terminatedByUserId IS NOT NULL
            )
        ),

    CONSTRAINT CK_TrustedConnection_TerminationTime
        CHECK (
            terminatedAtUtc IS NULL
            OR terminatedAtUtc >= createdAtUtc
        )
);';

SET @phase=N'dbo.DealPhoneParticipant';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealPhoneParticipant
(
    phoneParticipantId BIGINT IDENTITY(1,1) NOT NULL,
    phoneNumber NVARCHAR(32) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_DealPhoneParticipant_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    cancelledAtUtc DATETIME2(7) NULL,
    confirmedAtUtc DATETIME2(7) NULL,

    firstName NVARCHAR(200) NULL,
    lastName NVARCHAR(200) NULL,

    requestedByUserId BIGINT NOT NULL,

    CONSTRAINT PK_DealPhoneParticipant
        PRIMARY KEY (phoneParticipantId),

    CONSTRAINT FK_DealPhoneParticipant_RequestedBy
        FOREIGN KEY (requestedByUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_DealPhoneParticipant_PhoneNumber
        CHECK (LEN(TRIM(phoneNumber)) > 0),

    CONSTRAINT CK_DealPhoneParticipant_ConfirmationTime
        CHECK (
            confirmedAtUtc IS NULL
            OR confirmedAtUtc >= createdAtUtc
        ),

    CONSTRAINT CK_DealPhoneParticipant_CancellationTime
        CHECK (
            cancelledAtUtc IS NULL
            OR cancelledAtUtc >= createdAtUtc
        ),

    CONSTRAINT CK_DealPhoneParticipant_ConfirmedIdentity
        CHECK (
            confirmedAtUtc IS NULL
            OR (
                firstName IS NOT NULL
                AND lastName IS NOT NULL
                AND LEN(TRIM(firstName)) > 0
                AND LEN(TRIM(lastName)) > 0
            )
        )
);';

SET @phase=N'dbo.DealParticipant';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealParticipant
(
    participantId BIGINT IDENTITY(1,1) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_DealParticipant_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    trustedConnectionId BIGINT NULL,
    phoneConnectionId BIGINT NULL,
    deliveryRequesterUserId BIGINT NULL,

    CONSTRAINT PK_DealParticipant
        PRIMARY KEY (participantId),

    CONSTRAINT FK_DealParticipant_TrustedConnection
        FOREIGN KEY (trustedConnectionId)
        REFERENCES dbo.TrustedConnection (causedRequestId),

    CONSTRAINT FK_DealParticipant_PhoneConnection
        FOREIGN KEY (phoneConnectionId)
        REFERENCES dbo.DealPhoneParticipant (phoneParticipantId),

    CONSTRAINT FK_DealParticipant_DeliveryRequester
        FOREIGN KEY (deliveryRequesterUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_DealParticipant_ExactlyOneSource
        CHECK (
            CASE
                WHEN trustedConnectionId IS NOT NULL THEN 1
                ELSE 0
            END
            +
            CASE
                WHEN phoneConnectionId IS NOT NULL THEN 1
                ELSE 0
            END
            +
            CASE
                WHEN deliveryRequesterUserId IS NOT NULL THEN 1
                ELSE 0
            END
            = 1
        )
);';

SET @phase=N'dbo.DeliverySecret';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DeliverySecret
(
    deliverySecretId BIGINT IDENTITY(1,1) NOT NULL,
    confirmationTokenEncrypted VARBINARY(MAX) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_DeliverySecret_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    confirmedAtUtc DATETIME2(7) NULL,
    confirmedByUserId BIGINT NULL,

    CONSTRAINT PK_DeliverySecret
        PRIMARY KEY (deliverySecretId),

    CONSTRAINT FK_DeliverySecret_ConfirmedBy
        FOREIGN KEY (confirmedByUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_DeliverySecret_NotEmpty
        CHECK (DATALENGTH(confirmationTokenEncrypted) > 0),

    CONSTRAINT CK_DeliverySecret_ConfirmationConsistency
        CHECK (
            (
                confirmedAtUtc IS NULL
                AND confirmedByUserId IS NULL
            )
            OR
            (
                confirmedAtUtc IS NOT NULL
                AND confirmedByUserId IS NOT NULL
            )
        ),

    CONSTRAINT CK_DeliverySecret_ConfirmationTime
        CHECK (
            confirmedAtUtc IS NULL
            OR confirmedAtUtc >= createdAtUtc
        )
);';

SET @phase=N'dbo.DealNegotiation';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealNegotiation
(
    negotiationId BIGINT IDENTITY(1,1) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_DealNegotiation_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    cancelledAtUtc DATETIME2(7) NULL,
    cancelledByUserId BIGINT NULL,

    interactionContextId BIGINT NOT NULL,

    CONSTRAINT PK_DealNegotiation
        PRIMARY KEY (negotiationId),

    CONSTRAINT FK_DealNegotiation_InteractionContext
        FOREIGN KEY (interactionContextId)
        REFERENCES dbo.InteractionContext (interactionContextId),

    CONSTRAINT FK_DealNegotiation_CancelledBy
        FOREIGN KEY (cancelledByUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT CK_DealNegotiation_CancellationConsistency
        CHECK (
            (
                cancelledAtUtc IS NULL
                AND cancelledByUserId IS NULL
            )
            OR
            (
                cancelledAtUtc IS NOT NULL
                AND cancelledByUserId IS NOT NULL
            )
        ),

    CONSTRAINT CK_DealNegotiation_CancellationTime
        CHECK (
            cancelledAtUtc IS NULL
            OR cancelledAtUtc >= createdAtUtc
        )
);';

SET @phase=N'dbo.AllowedProposedRole';
EXEC sys.sp_executesql N'CREATE TABLE dbo.AllowedProposedRole
(
    proposerCode VARCHAR(64) NOT NULL,
    proposerDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_AllowedProposedRole
        PRIMARY KEY (proposerCode)
);';

SET @phase=N'dbo.DealEditableFields';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealEditableFields
(
    fieldCode VARCHAR(64) NOT NULL,

    deal_object_id INT NOT NULL,
    deal_column_id INT NOT NULL,
    deal_field_name SYSNAME NOT NULL,
    deal_field_type_id INT NOT NULL,

    proposerCode VARCHAR(64) NOT NULL,

    CONSTRAINT PK_DealEditableFields
        PRIMARY KEY (fieldCode),

    CONSTRAINT FK_DealEditableFields_AllowedProposedRole
        FOREIGN KEY (proposerCode)
        REFERENCES dbo.AllowedProposedRole (proposerCode),

    CONSTRAINT UQ_DealEditableFields_TargetColumn
        UNIQUE (deal_object_id, deal_column_id),

    CONSTRAINT CK_DealEditableFields_ColumnId
        CHECK (deal_column_id > 0),

    CONSTRAINT CK_DealEditableFields_TypeId
        CHECK (deal_field_type_id > 0)
);';

SET @phase=N'dbo.DealRevision';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealRevision
(
    revisionId BIGINT IDENTITY(1,1) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_DealRevision_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    authorUserId BIGINT NOT NULL,
    negotiationId BIGINT NOT NULL,

    CONSTRAINT PK_DealRevision
        PRIMARY KEY (revisionId),

    CONSTRAINT FK_DealRevision_Author
        FOREIGN KEY (authorUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT FK_DealRevision_DealNegotiation
        FOREIGN KEY (negotiationId)
        REFERENCES dbo.DealNegotiation (negotiationId)
);';

SET @phase=N'dbo.DealRevisionChange';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealRevisionChange
(
    changeId BIGINT IDENTITY(1,1) NOT NULL,

    newFieldValue NVARCHAR(MAX) NOT NULL,

    fieldCode VARCHAR(64) NOT NULL,
    revisionId BIGINT NOT NULL,

    CONSTRAINT PK_DealRevisionChange
        PRIMARY KEY (changeId),

    CONSTRAINT FK_DealRevisionChange_EditableField
        FOREIGN KEY (fieldCode)
        REFERENCES dbo.DealEditableFields (fieldCode),

    CONSTRAINT FK_DealRevisionChange_DealRevision
        FOREIGN KEY (revisionId)
        REFERENCES dbo.DealRevision (revisionId),

    CONSTRAINT UQ_DealRevisionChange_FieldRevision
        UNIQUE (fieldCode, revisionId)
);';

SET @phase=N'dbo.CollaborativeDeal';
EXEC sys.sp_executesql N'CREATE TABLE dbo.CollaborativeDeal
(
    negotiationId BIGINT NOT NULL,

    destinationCoordinates GEOGRAPHY NOT NULL,
    receivingCoordinates GEOGRAPHY NOT NULL,

    finalPriceWithoutCommission DECIMAL(18,2) NOT NULL,

    currency CHAR(3) NOT NULL
        CONSTRAINT DF_CollaborativeDeal_Currency
        DEFAULT ''UAH'',

    orderReference NVARCHAR(100) NOT NULL,

    agreedAtUtc DATETIME2(7) NOT NULL,

    senderParticipantId BIGINT NOT NULL,
    receiverParticipantId BIGINT NOT NULL,

    startDeliverySecretId BIGINT NOT NULL,
    finishDeliverySecretId BIGINT NOT NULL,


    CONSTRAINT PK_CollaborativeDeal
        PRIMARY KEY (negotiationId),


    CONSTRAINT FK_CollaborativeDeal_DealNegotiation
        FOREIGN KEY (negotiationId)
        REFERENCES dbo.DealNegotiation (negotiationId),

    CONSTRAINT FK_CollaborativeDeal_SenderParticipant
        FOREIGN KEY (senderParticipantId)
        REFERENCES dbo.DealParticipant (participantId),

    CONSTRAINT FK_CollaborativeDeal_ReceiverParticipant
        FOREIGN KEY (receiverParticipantId)
        REFERENCES dbo.DealParticipant (participantId),

    CONSTRAINT FK_CollaborativeDeal_StartDeliverySecret
        FOREIGN KEY (startDeliverySecretId)
        REFERENCES dbo.DeliverySecret (deliverySecretId),

    CONSTRAINT FK_CollaborativeDeal_FinishDeliverySecret
        FOREIGN KEY (finishDeliverySecretId)
        REFERENCES dbo.DeliverySecret (deliverySecretId),


    CONSTRAINT UQ_CollaborativeDeal_OrderReference
        UNIQUE (orderReference),

    CONSTRAINT UQ_CollaborativeDeal_StartDeliverySecret
        UNIQUE (startDeliverySecretId),

    CONSTRAINT UQ_CollaborativeDeal_FinishDeliverySecret
        UNIQUE (finishDeliverySecretId),


    CONSTRAINT CK_CollaborativeDeal_Price
        CHECK (finalPriceWithoutCommission > 0),

    CONSTRAINT CK_CollaborativeDeal_Currency
        CHECK (currency = ''UAH''),

    CONSTRAINT CK_CollaborativeDeal_OrderReference
        CHECK (LEN(TRIM(orderReference)) > 0),

    CONSTRAINT CK_CollaborativeDeal_DifferentParticipants
        CHECK (
            senderParticipantId <> receiverParticipantId
        ),

    CONSTRAINT CK_CollaborativeDeal_DifferentSecrets
        CHECK (
            startDeliverySecretId <> finishDeliverySecretId
        ),

    CONSTRAINT CK_CollaborativeDeal_DestinationCoordinates
        CHECK (
            destinationCoordinates.STSrid = 4326
            AND destinationCoordinates.STGeometryType() = N''Point''
            AND destinationCoordinates.STIsEmpty() = 0
        ),

    CONSTRAINT CK_CollaborativeDeal_ReceivingCoordinates
        CHECK (
            receivingCoordinates.STSrid = 4326
            AND receivingCoordinates.STGeometryType() = N''Point''
            AND receivingCoordinates.STIsEmpty() = 0
        )
);';

SET @phase=N'dbo.MerchantAccount';
EXEC sys.sp_executesql N'CREATE TABLE dbo.MerchantAccount
(
    merchantAccountId BIGINT IDENTITY(1,1) NOT NULL,

    providerCode VARCHAR(64) NOT NULL,
    externalAccountReference NVARCHAR(200) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_MerchantAccount_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    CONSTRAINT PK_MerchantAccount
        PRIMARY KEY (merchantAccountId),

    CONSTRAINT UQ_MerchantAccount_ProviderReference
        UNIQUE (
            providerCode,
            externalAccountReference
        ),

    CONSTRAINT CK_MerchantAccount_ProviderCode
        CHECK (LEN(TRIM(providerCode)) > 0),

    CONSTRAINT CK_MerchantAccount_ExternalReference
        CHECK (LEN(TRIM(externalAccountReference)) > 0)
);';

SET @phase=N'dbo.PaymentOperationType';
EXEC sys.sp_executesql N'CREATE TABLE dbo.PaymentOperationType
(
    operationCode VARCHAR(64) NOT NULL,
    operationDescription NVARCHAR(500) NOT NULL,

    nextOperationCode VARCHAR(64) NULL,

    CONSTRAINT PK_PaymentOperationType
        PRIMARY KEY (operationCode),

    CONSTRAINT FK_PaymentOperationType_NextOperation
        FOREIGN KEY (nextOperationCode)
        REFERENCES dbo.PaymentOperationType (operationCode),

    CONSTRAINT CK_PaymentOperationType_NotSelfReferencing
        CHECK (
            nextOperationCode IS NULL
            OR nextOperationCode <> operationCode
        )
);';

SET @phase=N'dbo.SelectedPaymentMethod';
EXEC sys.sp_executesql N'CREATE TABLE dbo.SelectedPaymentMethod
(
    choicedPaymentMethodId BIGINT IDENTITY(1,1) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_SelectedPaymentMethod_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    paymentMethodId BIGINT NOT NULL,
    negotiationId BIGINT NOT NULL,

    CONSTRAINT PK_SelectedPaymentMethod
        PRIMARY KEY (choicedPaymentMethodId),

    CONSTRAINT FK_SelectedPaymentMethod_PaymentMethod
        FOREIGN KEY (paymentMethodId)
        REFERENCES dbo.UserPaymentMethod (paymentMethodId),

    CONSTRAINT FK_SelectedPaymentMethod_CollaborativeDeal
        FOREIGN KEY (negotiationId)
        REFERENCES dbo.CollaborativeDeal (negotiationId)
);';

SET @phase=N'dbo.WFPOperationAttempt';
EXEC sys.sp_executesql N'CREATE TABLE dbo.WFPOperationAttempt
(
    attemptId BIGINT IDENTITY(1,1) NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_WFPOperationAttempt_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),


    wfpOperationType VARCHAR(64) NOT NULL,
    wfpTransactionStatus VARCHAR(64) NULL,

    wfpReasonCode INT NULL,
    wfpReason NVARCHAR(MAX) NULL,

    requestedAmount DECIMAL(18,2) NOT NULL,
    confirmedAmount DECIMAL(18,2) NULL,

    currency CHAR(3) NOT NULL,

    wfpAuthCode VARCHAR(64) NULL,
    wfpProcessingDateUtc DATETIME2(7) NULL,

    responseReceivedAtUtc DATETIME2(7) NULL,

    orderReference NVARCHAR(100) NOT NULL,

    wfpFee DECIMAL(18,2) NULL,

    maskedCardNumber VARCHAR(32) NULL,
    cardType VARCHAR(40) NULL,
    paymentSystem VARCHAR(64) NULL,


    attemptStatusCode VARCHAR(64) NOT NULL,
    merchantAccountId BIGINT NOT NULL,
    operationCode VARCHAR(64) NOT NULL,
    negotiationId BIGINT NOT NULL,


    CONSTRAINT PK_WFPOperationAttempt
        PRIMARY KEY (attemptId),


    CONSTRAINT FK_WFPOperationAttempt_AttemptStatus
        FOREIGN KEY (attemptStatusCode)
        REFERENCES dbo.AttemptStatus (attemptStatusCode),

    CONSTRAINT FK_WFPOperationAttempt_MerchantAccount
        FOREIGN KEY (merchantAccountId)
        REFERENCES dbo.MerchantAccount (merchantAccountId),

    CONSTRAINT FK_WFPOperationAttempt_OperationType
        FOREIGN KEY (operationCode)
        REFERENCES dbo.PaymentOperationType (operationCode),

    CONSTRAINT FK_WFPOperationAttempt_CollaborativeDeal
        FOREIGN KEY (negotiationId)
        REFERENCES dbo.CollaborativeDeal (negotiationId),


    CONSTRAINT CK_WFPOperationAttempt_RequestedAmount
        CHECK (requestedAmount > 0),

    CONSTRAINT CK_WFPOperationAttempt_Currency
        CHECK (LEN(TRIM(currency)) = 3),

    CONSTRAINT CK_WFPOperationAttempt_OrderReference
        CHECK (LEN(TRIM(orderReference)) > 0),

    CONSTRAINT CK_WFPOperationAttempt_OperationType
        CHECK (LEN(TRIM(wfpOperationType)) > 0)
);';

SET @phase=N'dbo.ReviewToUser';
EXEC sys.sp_executesql N'CREATE TABLE dbo.ReviewToUser
(
    reviewId BIGINT IDENTITY(1,1) NOT NULL,

    comment NVARCHAR(2000) NULL,
    rating TINYINT NOT NULL,

    createdAtUtc DATETIME2(7) NOT NULL
        CONSTRAINT DF_ReviewToUser_CreatedAtUtc
        DEFAULT SYSUTCDATETIME(),

    targetUserId BIGINT NOT NULL,
    authorUserId BIGINT NOT NULL,
    negotiationId BIGINT NOT NULL,


    CONSTRAINT PK_ReviewToUser
        PRIMARY KEY (reviewId),


    CONSTRAINT FK_ReviewToUser_Target
        FOREIGN KEY (targetUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT FK_ReviewToUser_Author
        FOREIGN KEY (authorUserId)
        REFERENCES dbo.UserAccount (userId),

    CONSTRAINT FK_ReviewToUser_CollaborativeDeal
        FOREIGN KEY (negotiationId)
        REFERENCES dbo.CollaborativeDeal (negotiationId),


    CONSTRAINT UQ_ReviewToUser_DealAuthor
        UNIQUE (negotiationId, authorUserId),


    CONSTRAINT CK_ReviewToUser_DifferentUsers
        CHECK (targetUserId <> authorUserId),

    CONSTRAINT CK_ReviewToUser_Rating
        CHECK (rating BETWEEN 1 AND 5),

    CONSTRAINT CK_ReviewToUser_Comment
        CHECK (
            comment IS NULL
            OR LEN(TRIM(comment)) > 0
        )
);';

SET @phase=N'dbo.DealPhoneParticipantStatus';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealPhoneParticipantStatus
(
    participantStatusCode VARCHAR(64) NOT NULL,
    statusDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_DealPhoneParticipantStatus
        PRIMARY KEY (participantStatusCode)
);';

SET @phase=N'dbo.ParticipantRole';
EXEC sys.sp_executesql N'CREATE TABLE dbo.ParticipantRole
(
    participantRoleCode VARCHAR(64) NOT NULL,
    participantDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_ParticipantRole
        PRIMARY KEY (participantRoleCode)
);';

SET @phase=N'dbo.DealParticipantSource';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealParticipantSource
(
    participantSourceCode VARCHAR(64) NOT NULL,
    sourceDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_DealParticipantSource
        PRIMARY KEY (participantSourceCode)
);';

SET @phase=N'dbo.DealParticipantStatus';
EXEC sys.sp_executesql N'CREATE TABLE dbo.DealParticipantStatus
(
    participantStatusCode VARCHAR(64) NOT NULL,
    statusDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_DealParticipantStatus
        PRIMARY KEY (participantStatusCode)
);';

SET @phase=N'dbo.InteractionParticipantRole';
EXEC sys.sp_executesql N'CREATE TABLE dbo.InteractionParticipantRole
(
    interactionParticipantRoleCode VARCHAR(64) NOT NULL,
    roleDescription NVARCHAR(500) NOT NULL,

    CONSTRAINT PK_InteractionParticipantRole
        PRIMARY KEY (interactionParticipantRoleCode)
);';

-- №1, 28–30, 32, 37. Збережені індекси інших таблиць не перебудовуються.
SET @phase=N'Індекси';
EXEC sys.sp_executesql N'CREATE UNIQUE INDEX UX_UserAccount_PhoneNumber
    ON dbo.UserAccount (phoneNumber)
    WHERE phoneNumber IS NOT NULL;

CREATE INDEX IX_TrustedConnectionRequest_SenderReceiver
ON dbo.TrustedConnectionRequest
(
    senderUserId,
    receiverUserId
)
INCLUDE
(
    rejectedByUserId,
    createAtUtc
);

CREATE INDEX IX_TrustedConnectionRequest_ReceiverSender
ON dbo.TrustedConnectionRequest
(
    receiverUserId,
    senderUserId
)
INCLUDE
(
    rejectedByUserId,
    createAtUtc
);

CREATE INDEX IX_DealParticipant_TrustedConnection
ON dbo.DealParticipant
(
    trustedConnectionId
)
WHERE trustedConnectionId IS NOT NULL;

CREATE INDEX IX_DealPhoneParticipant_PhoneNumber
ON dbo.DealPhoneParticipant
(
    phoneNumber,
    requestedByUserId
)
INCLUDE
(
    confirmedAtUtc,
    cancelledAtUtc
);

CREATE INDEX IX_DealParticipant_PhoneConnection
ON dbo.DealParticipant
(
    phoneConnectionId
)
WHERE phoneConnectionId IS NOT NULL;

CREATE INDEX IX_ReviewToUser_TargetCreatedAt
ON dbo.ReviewToUser
(
    targetUserId,
    createdAtUtc DESC,
    reviewId DESC
)
INCLUDE
(
    rating,
    authorUserId,
    negotiationId
);

CREATE INDEX IX_ValidatedDocument_User
ON dbo.ValidatedDocument
(
    userId,
    documentId
);

CREATE INDEX IX_IdentityVerification_DocumentLatest
ON dbo.IdentityVerification
(
    documentId,
    checkedAtUtc DESC,
    verificationId DESC
)
INCLUDE
(
    verificationCode,
    validUntilUtc
);

CREATE INDEX IX_UserPaymentMethod_User
ON dbo.UserPaymentMethod
(
    userId,
    disabledAtUtc,
    createdAtUtc DESC
);

CREATE INDEX IX_SelectedPaymentMethod_Deal
ON dbo.SelectedPaymentMethod
(
    negotiationId,
    createdAtUtc DESC,
    choicedPaymentMethodId DESC
)
INCLUDE (paymentMethodId);

CREATE INDEX IX_WFPOperationAttempt_DealOperation
ON dbo.WFPOperationAttempt
(
    negotiationId,
    operationCode,
    attemptStatusCode,
    createdAtUtc,
    attemptId
)
INCLUDE
(
    requestedAmount,
    confirmedAmount,
    currency,
    merchantAccountId,
    orderReference,
    wfpTransactionStatus,
    wfpReasonCode,
    wfpOperationType
);';

-- Код і опис відтворюються з фінальних довідників. Жодних акаунтів, угод, мерчантів чи платіжних фактів.
SET @phase=N'Довідники';
EXEC sys.sp_executesql N'INSERT dbo.ConnectionStatusCode ([connectionCode], [connectionDescription])
VALUES
    (N''Active'',N''Активний довірений зв’язок''),
    (N''Pending'',N''Очікує підтвердження''),
    (N''Rejected'',N''Запит відхилено''),
    (N''Terminated'',N''Довірений зв’язок припинено'');

INSERT dbo.DealParticipantSource ([participantSourceCode], [sourceDescription])
VALUES
    (N''DeliveryRequester'',N''Замовник доставки''),
    (N''PhoneParticipant'',N''Учасник, залучений за номером телефону''),
    (N''TrustedConnection'',N''Довірена особа замовника'');

INSERT dbo.DealParticipantStatus ([participantStatusCode], [statusDescription])
VALUES
    (N''Active'',N''Участь активна для угоди''),
    (N''Blocked'',N''Участь обмежена через блокування акаунта''),
    (N''Pending'',N''Очікується підтвердження участі''),
    (N''Rejected'',N''Участь відхилена або припинена'');

INSERT dbo.DealPhoneParticipantStatus ([participantStatusCode], [statusDescription])
VALUES
    (N''Active'',N''Участь активна для угоди''),
    (N''Pending'',N''Очікується підтвердження участі''),
    (N''Rejected'',N''Участь відхилена'');

INSERT dbo.InteractionParticipantRole ([interactionParticipantRoleCode], [roleDescription])
VALUES
    (N''Deliverer'',N''Кур’єр''),
    (N''DeliveryRequester'',N''Замовник доставки''),
    (N''ThirdParty'',N''Залучений учасник доставки'');

INSERT dbo.ParticipantRole ([participantRoleCode], [participantDescription])
VALUES
    (N''Receiver'',N''Отримувач посилки''),
    (N''Sender'',N''Відправник посилки'');

INSERT dbo.AllowedProposedRole ([proposerCode], [proposerDescription])
VALUES
    (N''Both'',N''Обидві сторони взаємодії''),
    (N''Deliverer'',N''Кур’єр''),
    (N''DeliveryRequester'',N''Замовник'');

INSERT dbo.PaymentOperationType ([operationCode], [operationDescription], [nextOperationCode])
VALUES
    (N''Authorization'',N''Авторизація та резервування коштів замовника'',N''Settlement''),
    (N''AuthorizationCancellation'',N''Скасування резервування коштів'',NULL),
    (N''CourierPayout'',N''Виплата винагороди кур’єру'',NULL),
    (N''PaymentRefund'',N''Повернення раніше списаних коштів'',NULL),
    (N''Settlement'',N''Списання зарезервованих коштів'',N''CourierPayout'');

INSERT INTO dbo.DealEditableFields
(
    fieldCode,
    deal_object_id,
    deal_column_id,
    deal_field_name,
    deal_field_type_id,
    proposerCode
)
SELECT
    f.fieldCode,
    c.object_id,
    c.column_id,
    c.name,
    c.user_type_id,
    f.proposerCode
FROM
(
    VALUES
    (
        ''PriceWithoutCommission'',
        ''finalPriceWithoutCommission'',
        ''Both''
    ),
    (
        ''Sender'',
        ''senderParticipantId'',
        ''DeliveryRequester''
    ),
    (
        ''Receiver'',
        ''receiverParticipantId'',
        ''DeliveryRequester''
    ),
    (
        ''destinationCoordinates'',
        ''destinationCoordinates'',
        ''Both''
    ),
    (
        ''receivingCoordinates'',
        ''receivingCoordinates'',
        ''Both''
    )
) AS f
(
    fieldCode,
    columnName,
    proposerCode
)
INNER JOIN sys.columns AS c
    ON c.object_id = OBJECT_ID(N''dbo.CollaborativeDeal'')
    AND c.name COLLATE DATABASE_DEFAULT = f.columnName COLLATE DATABASE_DEFAULT;

IF @@ROWCOUNT <> 5
    THROW 52014, N''Failed to initialize all editable fields.'', 1;

INSERT INTO dbo.DealExecutionStatus
(
    dealExecutionStatusCode,
    statusDescription
)
SELECT
    s.statusCode,
    s.statusDescription
FROM
(
    VALUES
    (
        ''AwaitingPaymentMethodSelection'',
        N''Очікується вибір платіжних методів''
    ),
    (
        ''AwaitingPaymentAuthorization'',
        N''Очікується авторизація коштів замовника''
    )
) AS s
(
    statusCode,
    statusDescription
)
WHERE NOT EXISTS
(
    SELECT 1
    FROM dbo.DealExecutionStatus AS des
    WHERE des.dealExecutionStatusCode = s.statusCode
);';

-- Фінальні визначення, включно з результатом №19, 20, 38 і 39. Порядок за графом залежностей.

SET @phase=N'dbo.vDealDeliveryState';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vDealDeliveryState
        AS

        SELECT
            d.finishDeliverySecretId,
            d.startDeliverySecretId,
            d.negotiationId,

            handover.confirmedAtUtc
                AS handoverConfirmedAtUtc,

            handover.confirmedByUserId
                AS handoverConfirmedByUserId,

            delivery.confirmedAtUtc
                AS deliveryConfirmedAtUtc,

            delivery.confirmedByUserId
                AS deliveryConfirmedByUserId,

            CAST(
                CASE
                    WHEN handover.confirmedAtUtc IS NOT NULL
                        THEN 1
                    ELSE 0
                END
                AS BIT
            ) AS isHandoverConfirmed,

            CAST(
                CASE
                    WHEN delivery.confirmedAtUtc IS NOT NULL
                        THEN 1
                    ELSE 0
                END
                AS BIT
            ) AS isDeliveryConfirmed

        FROM dbo.CollaborativeDeal AS d

        JOIN dbo.DeliverySecret AS handover
            ON handover.deliverySecretId =
                d.startDeliverySecretId

        JOIN dbo.DeliverySecret AS delivery
            ON delivery.deliverySecretId =
                d.finishDeliverySecretId;
    ';

SET @phase=N'dbo.vDealPhoneParticipantDetails';
EXEC sys.sp_executesql N'CREATE   VIEW dbo.vDealPhoneParticipantDetails
AS

SELECT
    p.phoneParticipantId,
    p.phoneNumber,

    p.firstName,
    p.lastName,

    p.createdAtUtc,
    p.confirmedAtUtc,
    p.cancelledAtUtc,

    p.requestedByUserId,

    CAST(
        CASE
            WHEN p.cancelledAtUtc IS NOT NULL
                THEN ''Rejected''
    
            WHEN p.confirmedAtUtc IS NOT NULL
                THEN ''Active''
    
            ELSE ''Pending''
        END
        AS VARCHAR(64)
    ) AS participantStatusCode

FROM dbo.DealPhoneParticipant AS p;

';

SET @phase=N'dbo.vDealRepeatedPaymentOperations';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vDealRepeatedPaymentOperations

AS

    SELECT

        negotiationId,
        operationCode,

        COUNT_BIG(*) AS reportedSuccessCount,

        MIN(createdAtUtc) AS firstAttemptAtUtc,

        MAX(createdAtUtc) AS lastAttemptAtUtc,

        SUM
        (
            CONVERT(DECIMAL(38,2), confirmedAmount)
        ) AS totalReportedConfirmedAmount

    FROM dbo.WFPOperationAttempt

    WHERE attemptStatusCode = ''Succeeded''

    GROUP BY
        negotiationId,
        operationCode

    HAVING COUNT_BIG(*) > 1;

';

SET @phase=N'dbo.vDealRevisionDetails';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vDealRevisionDetails
        AS

        -- 1. Numbering of revisions within each negotiation

        WITH RankedRevisions AS
        (
            SELECT
                r.negotiationId,
                n.interactionContextId,
                r.revisionId,
                r.createdAtUtc,
                r.authorUserId,

                ROW_NUMBER() OVER
                (
                    PARTITION BY r.negotiationId
                    ORDER BY
                        r.createdAtUtc,
                        r.revisionId
                ) AS revisionNumber,

                COUNT_BIG(*) OVER
                (
                    PARTITION BY r.negotiationId
                ) AS revisionCount

            FROM dbo.DealRevision AS r

            INNER JOIN dbo.DealNegotiation AS n
                ON n.negotiationId = r.negotiationId
        ),

        -- 2. Changes associated with numbered revisions

        RevisionChanges AS
        (
            SELECT
                r.negotiationId,
                r.revisionNumber,
                f.fieldCode,
                c.newFieldValue

            FROM RankedRevisions AS r

            INNER JOIN dbo.DealRevisionChange AS c
                ON c.revisionId = r.revisionId

            INNER JOIN dbo.DealEditableFields AS f
                ON f.fieldCode = c.fieldCode
        ),

        -- 3. Reconstruction of terms at each revision

        ReconstructedRevisions AS
        (
            SELECT
                r.*,

                terms.destinationCoordinates,
                terms.receivingCoordinates,
                terms.finalPriceWithoutCommission,
                terms.senderParticipantId,
                terms.receiverParticipantId

            FROM RankedRevisions AS r

            OUTER APPLY
            (
                SELECT
                    MAX
                    (
                        CASE
                            WHEN c.fieldCode =
                                ''destinationCoordinates''
                            THEN c.newFieldValue
                        END
                    ) AS destinationCoordinates,

                    MAX
                    (
                        CASE
                            WHEN c.fieldCode =
                                ''receivingCoordinates''
                            THEN c.newFieldValue
                        END
                    ) AS receivingCoordinates,

                    MAX
                    (
                        CASE
                            WHEN c.fieldCode =
                                ''PriceWithoutCommission''
                            THEN c.newFieldValue
                        END
                    ) AS finalPriceWithoutCommission,

                    MAX
                    (
                        CASE
                            WHEN c.fieldCode = ''Sender''
                            THEN c.newFieldValue
                        END
                    ) AS senderParticipantId,

                    MAX
                    (
                        CASE
                            WHEN c.fieldCode = ''Receiver''
                            THEN c.newFieldValue
                        END
                    ) AS receiverParticipantId

                FROM
                (
                    SELECT
                        c.fieldCode,
                        c.newFieldValue,

                        ROW_NUMBER() OVER
                        (
                            PARTITION BY c.fieldCode
                            ORDER BY c.revisionNumber DESC
                        ) AS changeRank

                    FROM RevisionChanges AS c

                    WHERE c.negotiationId = r.negotiationId

                        AND c.revisionNumber <=
                            r.revisionNumber

                ) AS c

                WHERE c.changeRank = 1

            ) AS terms
        )

        -- 4. Public view contract

        SELECT
            r.negotiationId,
            r.interactionContextId,
            r.revisionId,
            r.revisionNumber,
            r.createdAtUtc,
            r.authorUserId,

            CAST
            (
                CASE
                    WHEN r.revisionNumber = r.revisionCount
                    THEN 1
                    ELSE 0
                END AS BIT
            ) AS isLatestRevision,

            CASE
                WHEN r.destinationCoordinates IS NOT NULL
                THEN geography::STGeomFromText
                (
                    r.destinationCoordinates,
                    4326
                )
                ELSE NULL
            END AS destinationCoordinates,

            CASE
                WHEN r.receivingCoordinates IS NOT NULL
                THEN geography::STGeomFromText
                (
                    r.receivingCoordinates,
                    4326
                )
                ELSE NULL
            END AS receivingCoordinates,

            TRY_CONVERT
            (
                DECIMAL(18, 2),
                r.finalPriceWithoutCommission
            ) AS finalPriceWithoutCommission,

            TRY_CONVERT
            (
                BIGINT,
                r.senderParticipantId
            ) AS senderParticipantId,

            TRY_CONVERT
            (
                BIGINT,
                r.receiverParticipantId
            ) AS receiverParticipantId

        FROM ReconstructedRevisions AS r;
    ';

SET @phase=N'dbo.vTrustedConnectionDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vTrustedConnectionDetails
AS

SELECT
    CAST(
        CASE
            WHEN r.rejectedByUserId IS NOT NULL
                AND c.causedRequestId IS NULL
                THEN ''Rejected''

            WHEN r.rejectedByUserId IS NULL
                AND c.causedRequestId IS NULL
                THEN ''Pending''

            WHEN r.rejectedByUserId IS NULL
                AND c.causedRequestId IS NOT NULL
                AND c.terminatedAtUtc IS NULL
                THEN ''Active''

            WHEN r.rejectedByUserId IS NULL
                AND c.causedRequestId IS NOT NULL
                AND c.terminatedAtUtc IS NOT NULL
                THEN ''Terminated''

            ELSE NULL
        END
        AS VARCHAR(64)
    ) AS connectionCode,

    r.requestId,

    c.causedRequestId AS connectionId,
    c.createdAtUtc AS connectionCreatedAtUtc,

    c.terminatedAtUtc,
    c.terminatedByUserId,

    r.createAtUtc AS requestSendedAtUtc,
    r.rejectedByUserId,

    r.senderUserId AS initiatorUserId,
    r.receiverUserId,

    receiver.phoneNumber AS receiverPhoneNumber

FROM dbo.TrustedConnectionRequest AS r

LEFT JOIN dbo.TrustedConnection AS c
    ON c.causedRequestId = r.requestId

INNER JOIN dbo.UserAccount AS receiver
    ON receiver.userId = r.receiverUserId;

';

SET @phase=N'dbo.vDealParticipantDetails';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vDealParticipantDetails
        AS

        --------------------------------------------------
        -- 4.1. Визначення актуальних учасників
        --------------------------------------------------

        WITH CurrentParticipants AS
        (
            SELECT
                n.negotiationId,

                ri.authorDeliveryRequesterUserId
                    AS requesterUserId,

                roles.participantRoleCode,

                CASE
                    WHEN d.negotiationId IS NOT NULL
                        THEN roles.agreedParticipantId
                    ELSE proposed.participantId
                END AS participantId

            FROM dbo.DealNegotiation AS n

            JOIN dbo.InteractionContext AS i
                ON i.interactionContextId =
                    n.interactionContextId

            JOIN dbo.DeliveryRequesterIntent AS ri
                ON ri.deliveryRequesterIntentId =
                    i.deliveryRequesterIntentId

            LEFT JOIN dbo.CollaborativeDeal AS d
                ON d.negotiationId = n.negotiationId

            CROSS APPLY
            (
                VALUES
                    (
                        CAST(''Sender'' AS VARCHAR(64)),
                        d.senderParticipantId
                    ),
                    (
                        CAST(''Receiver'' AS VARCHAR(64)),
                        d.receiverParticipantId
                    )
            ) AS roles
            (
                participantRoleCode,
                agreedParticipantId
            )

            OUTER APPLY
            (
                SELECT TOP (1)
                    TRY_CONVERT(BIGINT, c.newFieldValue)
                        AS participantId

                FROM dbo.DealRevision AS r

                JOIN dbo.DealRevisionChange AS c
                    ON c.revisionId = r.revisionId

                WHERE r.negotiationId = n.negotiationId

                    AND c.fieldCode =
                        roles.participantRoleCode

                    AND d.negotiationId IS NULL

                ORDER BY
                    r.createdAtUtc DESC,
                    r.revisionId DESC

            ) AS proposed
        ),

        --------------------------------------------------
        -- 4.2. Визначення джерела ідентичності
        --------------------------------------------------

        ParticipantIdentity AS
        (
            SELECT
                cp.negotiationId,
                cp.requesterUserId,
                cp.participantRoleCode,
                p.participantId,

                CAST(
                    CASE
                        WHEN p.deliveryRequesterUserId IS NOT NULL
                            THEN ''DeliveryRequester''

                        WHEN p.trustedConnectionId IS NOT NULL
                            THEN ''TrustedConnection''

                        WHEN p.phoneConnectionId IS NOT NULL
                            THEN ''PhoneParticipant''
                    END
                    AS VARCHAR(64)
                ) AS participantSourceCode,

                --------------------------------------------------
                -- Ідентичність зареєстрованого учасника
                --------------------------------------------------

                CASE
                    WHEN p.deliveryRequesterUserId =
                        cp.requesterUserId
                        THEN p.deliveryRequesterUserId

                    WHEN tc.initiatorUserId =
                        cp.requesterUserId
                        THEN tc.receiverUserId

                    WHEN tc.receiverUserId =
                        cp.requesterUserId
                        THEN tc.initiatorUserId

                    ELSE NULL
                END AS userId,

                p.trustedConnectionId,

                p.phoneConnectionId
                    AS phoneParticipantId,

                tc.connectionCode,

                ph.participantStatusCode
                    AS phoneParticipantStatusCode,

                ph.phoneNumber AS participantPhoneNumber,
                ph.firstName AS participantFirstName,
                ph.lastName AS participantLastName

            FROM CurrentParticipants AS cp

            JOIN dbo.DealParticipant AS p
                ON p.participantId = cp.participantId

            LEFT JOIN dbo.vTrustedConnectionDetails AS tc
                ON tc.connectionId = p.trustedConnectionId

                AND
                (
                    tc.initiatorUserId = cp.requesterUserId
                    OR
                    tc.receiverUserId = cp.requesterUserId
                )

            LEFT JOIN dbo.vDealPhoneParticipantDetails AS ph
                ON ph.phoneParticipantId = p.phoneConnectionId

                AND ph.requestedByUserId = cp.requesterUserId
        )

        --------------------------------------------------
        -- 4.3. Формування результуючого представлення
        --------------------------------------------------

        SELECT
            p.participantSourceCode,
            p.participantRoleCode,
            p.negotiationId,
            p.participantId,
            p.userId,

            --------------------------------------------------
            -- Контактні та персональні дані
            --------------------------------------------------

            CASE
                WHEN p.participantSourceCode = ''PhoneParticipant''
                    THEN p.participantPhoneNumber

                ELSE u.phoneNumber
            END AS phoneNumber,

            CASE
                WHEN p.participantSourceCode = ''PhoneParticipant''
                    THEN p.participantFirstName

                ELSE doc.givenName
            END AS firstName,

            CASE
                WHEN p.participantSourceCode = ''PhoneParticipant''
                    THEN p.participantLastName

                ELSE doc.familyName
            END AS lastName,

            p.trustedConnectionId,
            p.phoneParticipantId,

            --------------------------------------------------
            -- Уніфікація станів участі
            --------------------------------------------------

            CAST(
                CASE

                    -- Замовник

                    WHEN p.participantSourceCode =
                        ''DeliveryRequester''
                    THEN
                        CASE
                            WHEN u.isBlocked = 1
                                THEN ''Blocked''

                            WHEN u.isBlocked = 0
                                THEN ''Active''

                            ELSE NULL
                        END

                    -- Довірена особа

                    WHEN p.participantSourceCode =
                        ''TrustedConnection''
                    THEN
                        CASE
                            WHEN p.connectionCode = ''Terminated''
                                THEN ''Rejected''

                            WHEN p.connectionCode = ''Active''
                                AND u.isBlocked = 1
                                THEN ''Blocked''

                            WHEN p.connectionCode = ''Active''
                                AND u.isBlocked = 0
                                THEN ''Active''

                            ELSE NULL
                        END

                    -- Телефонний учасник

                    WHEN p.participantSourceCode =
                        ''PhoneParticipant''
                    THEN
                        CASE
                            WHEN p.phoneParticipantStatusCode IN
                            (
                                ''Active'',
                                ''Pending'',
                                ''Rejected''
                            )
                            THEN p.phoneParticipantStatusCode

                            ELSE NULL
                        END

                    ELSE NULL

                END
                AS VARCHAR(64)
            ) AS participantStatusCode,

            CAST(
                CASE
                    WHEN p.userId = p.requesterUserId
                        THEN 1

                    ELSE 0
                END
                AS BIT
            ) AS isDeliveryRequester

        FROM ParticipantIdentity AS p

        LEFT JOIN dbo.UserAccount AS u
            ON u.userId = p.userId

        --------------------------------------------------
        -- 4.4. Отримання імені з верифікованого документа
        --------------------------------------------------

        OUTER APPLY
        (
            SELECT TOP (1)
                card.givenName,
                card.familyName

            FROM dbo.ValidatedDocument AS vd

            JOIN dbo.IDCardData AS card
                ON card.documentId = vd.documentId

            JOIN dbo.IdentityVerification AS iv
                ON iv.documentId = vd.documentId

            WHERE vd.userId = p.userId
                AND iv.verificationCode = ''Succeeded''

            ORDER BY
                iv.checkedAtUtc DESC,
                iv.verificationId DESC

        ) AS doc;
    ';

SET @phase=N'dbo.vInteractionParticipant';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vInteractionParticipant
        AS

        --------------------------------------------------
        -- 2.1. Визначення контексту взаємодії
        --------------------------------------------------

        WITH InteractionScope AS
        (
            SELECT
                i.interactionContextId,
                n.negotiationId,

                di.authorDelivererUserId
                    AS delivererUserId,

                ri.authorDeliveryRequesterUserId
                    AS requesterUserId

            FROM dbo.InteractionContext AS i

            JOIN dbo.DelivererIntent AS di
                ON di.delivererIntentId =
                    i.delivererIntentId

            JOIN dbo.DeliveryRequesterIntent AS ri
                ON ri.deliveryRequesterIntentId =
                    i.deliveryRequesterIntentId

            LEFT JOIN dbo.DealNegotiation AS n
                ON n.interactionContextId =
                    i.interactionContextId
        )

        --------------------------------------------------
        -- 2.2. Кур’єр
        --------------------------------------------------

        SELECT
            s.interactionContextId,
            s.negotiationId,

            u.userId,

            CAST(NULL AS BIGINT) AS participantId,

            CAST(NULL AS VARCHAR(64))
                AS participantRoleCode,

            CAST(
                CASE
                    WHEN u.isBlocked = 1
                        THEN ''Blocked''
                    ELSE ''Active''
                END
                AS VARCHAR(64)
            ) AS participantStatusCode,

            CAST(NULL AS BIGINT)
                AS phoneParticipantId,

            CAST(''Deliverer'' AS VARCHAR(64))
                AS interactionParticipantRoleCode

        FROM InteractionScope AS s

        JOIN dbo.UserAccount AS u
            ON u.userId = s.delivererUserId

        UNION ALL

        --------------------------------------------------
        -- 2.3. Замовник без визначеної ролі у доставці
        --------------------------------------------------

        SELECT
            s.interactionContextId,
            s.negotiationId,

            u.userId,

            CAST(NULL AS BIGINT),
            CAST(NULL AS VARCHAR(64)),

            CAST(
                CASE
                    WHEN u.isBlocked = 1
                        THEN ''Blocked''
                    ELSE ''Active''
                END
                AS VARCHAR(64)
            ),

            CAST(NULL AS BIGINT),

            CAST(''DeliveryRequester'' AS VARCHAR(64))

        FROM InteractionScope AS s

        JOIN dbo.UserAccount AS u
            ON u.userId = s.requesterUserId

        WHERE NOT EXISTS
        (
            SELECT 1

            FROM dbo.vDealParticipantDetails AS p

            WHERE p.negotiationId = s.negotiationId
                AND p.isDeliveryRequester = 1
                AND p.userId = s.requesterUserId
        )

        UNION ALL

        --------------------------------------------------
        -- 2.4. Визначені учасники фізичної доставки
        --------------------------------------------------

        SELECT
            s.interactionContextId,
            s.negotiationId,

            p.userId,
            p.participantId,
            p.participantRoleCode,
            p.participantStatusCode,
            p.phoneParticipantId,

            CAST(
                CASE
                    WHEN p.isDeliveryRequester = 1
                        AND p.userId = s.requesterUserId
                        THEN ''DeliveryRequester''

                    ELSE ''ThirdParty''
                END
                AS VARCHAR(64)
            )

        FROM InteractionScope AS s

        JOIN dbo.vDealParticipantDetails AS p
            ON p.negotiationId = s.negotiationId;
    ';

SET @phase=N'dbo.vDealSelectedPaymentMethod';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vDealSelectedPaymentMethod
        AS

        WITH InteractionParticipants AS
        (
            SELECT DISTINCT
                negotiationId,
                userId,
                interactionParticipantRoleCode
            FROM dbo.vInteractionParticipant
            WHERE interactionParticipantRoleCode IN
            (
                ''Deliverer'',
                ''DeliveryRequester''
            )
        ),
        RankedPaymentMethods AS
        (
            SELECT
                d.negotiationId,
                pm.userId,
                spm.choicedPaymentMethodId,
                spm.createdAtUtc AS selectedAtUtc,
                pm.paymentMethodId,
                pm.maskedCardNumber,
                pm.cardType,
                pm.disabledAtUtc,

                ROW_NUMBER() OVER
                (
                    PARTITION BY
                        d.negotiationId,
                        pm.userId
                    ORDER BY
                        spm.createdAtUtc DESC,
                        spm.choicedPaymentMethodId DESC
                ) AS selectionRank

            FROM dbo.CollaborativeDeal AS d

            INNER JOIN dbo.SelectedPaymentMethod AS spm
                ON spm.negotiationId = d.negotiationId

            INNER JOIN dbo.UserPaymentMethod AS pm
                ON pm.paymentMethodId = spm.paymentMethodId
        )

        SELECT
            ip.interactionParticipantRoleCode,
            rpm.negotiationId,
            rpm.userId,
            rpm.choicedPaymentMethodId,
            rpm.selectedAtUtc,
            rpm.paymentMethodId,
            rpm.maskedCardNumber,
            rpm.cardType,

            CAST
            (
                CASE
                    WHEN rpm.selectionRank = 1
                        AND rpm.disabledAtUtc IS NULL
                    THEN 1
                    ELSE 0
                END
                AS BIT
            ) AS isPaymentActive

        FROM RankedPaymentMethods AS rpm

        INNER JOIN InteractionParticipants AS ip
            ON ip.negotiationId = rpm.negotiationId
            AND ip.userId = rpm.userId;
    ';

SET @phase=N'dbo.vDealPaymentState';
EXEC sys.sp_executesql N'
        CREATE   VIEW dbo.vDealPaymentState
        AS

        -- 1. Historical pricing policy

        WITH DealScope AS
        (
            SELECT
                d.negotiationId,
                d.finalPriceWithoutCommission,
                d.currency,
                d.orderReference,
                n.cancelledAtUtc,

                CASE
                    WHEN pp.policyCount = 1
                        AND pp.commissionRate BETWEEN 0 AND 1
                    THEN pp.commissionRate
                    ELSE NULL
                END AS relevantCommissionRate

            FROM dbo.CollaborativeDeal AS d

            INNER JOIN dbo.DealNegotiation AS n
                ON n.negotiationId = d.negotiationId

            INNER JOIN dbo.InteractionContext AS i
                ON i.interactionContextId = n.interactionContextId

            OUTER APPLY
            (
                SELECT
                    COUNT_BIG(*) AS policyCount,
                    MIN(p.commissionRate) AS commissionRate

                FROM dbo.PricingPolicy FOR SYSTEM_TIME ALL AS p

                WHERE p.validFrom <= i.interactionStartAtUtc
                    AND p.validTo > i.interactionStartAtUtc
            ) AS pp
        ),

        -- 2. Financial terms

        CommissionCalculation AS
        (
            SELECT
                ds.*,

                TRY_CONVERT
                (
                    DECIMAL(18, 2),
                    ROUND
                    (
                        ds.finalPriceWithoutCommission
                        * ds.relevantCommissionRate,
                        2
                    )
                ) AS commissionAmount

            FROM DealScope AS ds
        ),

        PaymentTerms AS
        (
            SELECT
                cc.*,

                TRY_CONVERT
                (
                    DECIMAL(18, 2),
                    cc.finalPriceWithoutCommission
                    + cc.commissionAmount
                ) AS finalPriceWithCommission

            FROM CommissionCalculation AS cc
        ),

        -- 3. Selected payment methods

        PaymentMethodState AS
        (
            SELECT
                negotiationId,

                MAX
                (
                    CASE
                        WHEN interactionParticipantRoleCode =
                            ''DeliveryRequester''
                            AND isPaymentActive = 1
                        THEN 1 ELSE 0
                    END
                ) AS isDeliveryRequesterPaymentMethodSelected,

                MAX
                (
                    CASE
                        WHEN interactionParticipantRoleCode =
                            ''Deliverer''
                            AND isPaymentActive = 1
                        THEN 1 ELSE 0
                    END
                ) AS isDelivererPaymentMethodSelected

            FROM dbo.vDealSelectedPaymentMethod

            GROUP BY negotiationId
        ),

        -- 4. Payment attempts and expected results

        AttemptData AS
        (
            SELECT
                a.*,

                pt.currency AS expectedCurrency,
                pt.orderReference AS expectedOrderReference,

                CASE
                    WHEN a.operationCode = ''CourierPayout''
                    THEN pt.finalPriceWithoutCommission

                    WHEN a.operationCode IN
                    (
                        ''Authorization'',
                        ''Settlement'',
                        ''AuthorizationCancellation'',
                        ''PaymentRefund''
                    )
                    THEN pt.finalPriceWithCommission
                END AS expectedAmount,

                CASE a.operationCode
                    WHEN ''Authorization''
                        THEN ''WAITINGAUTHCOMPLETE''

                    WHEN ''Settlement''
                        THEN ''APPROVED''

                    WHEN ''CourierPayout''
                        THEN ''APPROVED''

                    WHEN ''AuthorizationCancellation''
                        THEN ''VOIDED''

                    WHEN ''PaymentRefund''
                        THEN ''REFUNDED''
                END AS expectedProviderStatus,

                UPPER(TRIM(a.wfpTransactionStatus))
                    AS normalizedProviderStatus,

                UPPER(TRIM(a.wfpOperationType))
                    AS normalizedOperationType,

                COALESCE
                (
                    a.wfpProcessingDateUtc,
                    a.responseReceivedAtUtc
                ) AS operationCompletedAtUtc,

                ROW_NUMBER() OVER
                (
                    PARTITION BY a.negotiationId
                    ORDER BY a.createdAtUtc, a.attemptId
                ) AS attemptSequence

            FROM dbo.WFPOperationAttempt AS a

            INNER JOIN PaymentTerms AS pt
                ON pt.negotiationId = a.negotiationId
        ),

        -- 5. Validation of operation parameters

        AttemptValidation AS
        (
            SELECT
                a.*,

                CASE
                    WHEN
                    (
                        a.operationCode = ''Authorization''
                        AND a.normalizedOperationType IN
                        (
                            ''AUTH'',
                            ''CHARGE'',
                            ''PURCHASE''
                        )
                    )
                    OR
                    (
                        a.operationCode = ''Settlement''
                        AND a.normalizedOperationType = ''SETTLE''
                    )
                    OR
                    (
                        a.operationCode = ''CourierPayout''
                        AND a.normalizedOperationType = ''P2P_CREDIT''
                    )
                    OR
                    (
                        a.operationCode = ''AuthorizationCancellation''
                        AND a.normalizedOperationType IN
                        (
                            ''VOID'',
                            ''REFUND''
                        )
                    )
                    OR
                    (
                        a.operationCode = ''PaymentRefund''
                        AND a.normalizedOperationType = ''REFUND''
                    )
                    THEN 1
                    ELSE 0
                END AS isOperationTypeConsistent,

                CASE
                    WHEN a.normalizedProviderStatus IN
                    (
                        ''WAITINGAUTHCOMPLETE'',
                        ''APPROVED'',
                        ''VOIDED'',
                        ''REFUNDED''
                    )
                    THEN 1
                    ELSE 0
                END AS isProviderPositiveResult,

                CASE
                    WHEN a.operationCode = ''CourierPayout''
                    THEN 1

                    WHEN a.orderReference
                        COLLATE Latin1_General_100_BIN2 =
                        a.expectedOrderReference
                        COLLATE Latin1_General_100_BIN2
                    THEN 1

                    ELSE 0
                END AS isOrderReferenceConsistent

            FROM AttemptData AS a
        ),

        -- 6. Semantic interpretation of attempts

        EvaluatedAttempts AS
        (
            SELECT
                a.*,

                -- Successful execution of the planned operation

                CASE
                    WHEN a.attemptStatusCode = ''Succeeded''

                        AND a.normalizedProviderStatus =
                            a.expectedProviderStatus

                        AND a.wfpReasonCode = 1100

                        AND a.isOperationTypeConsistent = 1

                        AND a.isOrderReferenceConsistent = 1

                        AND a.expectedAmount IS NOT NULL

                        AND a.requestedAmount = a.expectedAmount

                        AND a.confirmedAmount = a.expectedAmount

                        AND a.currency = a.expectedCurrency

                    THEN 1
                    ELSE 0
                END AS isSemanticSuccess,

                -- Unknown or insufficiently confirmed outcome

                CASE
                    WHEN a.attemptStatusCode IN
                    (
                        ''ProviderPending'',
                        ''CommunicationError''
                    )
                    THEN 1

                    WHEN a.normalizedProviderStatus IS NULL
                    THEN 1

                    WHEN a.normalizedProviderStatus NOT IN
                    (
                        ''WAITINGAUTHCOMPLETE'',
                        ''APPROVED'',
                        ''VOIDED'',
                        ''REFUNDED'',
                        ''DECLINED''
                    )
                    THEN 1

                    WHEN
                    (
                        a.isProviderPositiveResult = 1
                        OR a.attemptStatusCode = ''Succeeded''
                    )
                    AND
                    (
                        a.confirmedAmount IS NULL
                        OR a.wfpReasonCode IS NULL
                    )
                    THEN 1

                    ELSE 0
                END AS isOutcomeUncertain,

                -- Detected inconsistency

                CASE
                    WHEN a.expectedAmount IS NULL
                        OR a.isOperationTypeConsistent = 0
                        OR a.isOrderReferenceConsistent = 0
                        OR a.requestedAmount <> a.expectedAmount
                        OR a.currency <> a.expectedCurrency
                    THEN 1

                    WHEN
                    (
                        a.isProviderPositiveResult = 1
                        OR a.attemptStatusCode = ''Succeeded''
                    )
                    AND a.confirmedAmount IS NOT NULL
                    AND a.confirmedAmount <> a.expectedAmount
                    THEN 1

                    WHEN a.isProviderPositiveResult = 1
                        AND a.normalizedProviderStatus <>
                            a.expectedProviderStatus
                    THEN 1

                    WHEN a.isProviderPositiveResult = 1
                        AND a.wfpReasonCode IS NOT NULL
                        AND a.wfpReasonCode <> 1100
                    THEN 1

                    WHEN a.isProviderPositiveResult = 1
                        AND a.attemptStatusCode = ''ProviderRejected''
                    THEN 1

                    WHEN a.attemptStatusCode = ''Succeeded''
                        AND a.normalizedProviderStatus IS NOT NULL
                        AND a.normalizedProviderStatus <>
                            a.expectedProviderStatus
                    THEN 1

                    WHEN a.attemptStatusCode = ''ProviderRejected''
                        AND a.confirmedAmount > 0
                    THEN 1

                    ELSE 0
                END AS hasAttemptInconsistency

            FROM AttemptValidation AS a
        ),

        -- 7. Aggregation of payment facts

        AttemptSummary AS
        (
            SELECT
                negotiationId,

                COUNT_BIG
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Authorization''
                    THEN 1 END
                ) AS authorizationCount,

                COUNT_BIG
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Settlement''
                    THEN 1 END
                ) AS settlementCount,

                COUNT_BIG
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''CourierPayout''
                    THEN 1 END
                ) AS payoutCount,

                COUNT_BIG
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''AuthorizationCancellation''
                    THEN 1 END
                ) AS cancellationCount,

                COUNT_BIG
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''PaymentRefund''
                    THEN 1 END
                ) AS refundCount,

                -- First successful operation timestamps

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Authorization''
                    THEN operationCompletedAtUtc END
                ) AS authorizedAtUtc,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Settlement''
                    THEN operationCompletedAtUtc END
                ) AS settledAtUtc,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''CourierPayout''
                    THEN operationCompletedAtUtc END
                ) AS courierPaidAtUtc,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''AuthorizationCancellation''
                    THEN operationCompletedAtUtc END
                ) AS authorizationCancelledAtUtc,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''PaymentRefund''
                    THEN operationCompletedAtUtc END
                ) AS paymentRefundedAtUtc,

                -- Sequence of successful operations

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Authorization''
                    THEN attemptSequence END
                ) AS authorizationSequence,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''Settlement''
                    THEN attemptSequence END
                ) AS settlementSequence,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''CourierPayout''
                    THEN attemptSequence END
                ) AS payoutSequence,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''AuthorizationCancellation''
                    THEN attemptSequence END
                ) AS cancellationSequence,

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode = ''PaymentRefund''
                    THEN attemptSequence END
                ) AS refundSequence,

                -- Merchant consistency for the customer payment

                MIN
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode <> ''CourierPayout''
                    THEN merchantAccountId END
                ) AS minPaymentMerchantId,

                MAX
                (
                    CASE WHEN isSemanticSuccess = 1
                        AND operationCode <> ''CourierPayout''
                    THEN merchantAccountId END
                ) AS maxPaymentMerchantId,

                MAX(isOutcomeUncertain)
                    AS isPaymentOutcomeUncertain,

                MAX(hasAttemptInconsistency)
                    AS hasAttemptInconsistency

            FROM EvaluatedAttempts

            GROUP BY negotiationId
        ),

        -- 8. Complete payment facts for every agreed deal

        PaymentFacts AS
        (
            SELECT
                pt.*,

                COALESCE
                (
                    pm.isDeliveryRequesterPaymentMethodSelected,
                    0
                ) AS isDeliveryRequesterPaymentMethodSelected,

                COALESCE
                (
                    pm.isDelivererPaymentMethodSelected,
                    0
                ) AS isDelivererPaymentMethodSelected,

                COALESCE(s.authorizationCount, 0)
                    AS authorizationCount,

                COALESCE(s.settlementCount, 0)
                    AS settlementCount,

                COALESCE(s.payoutCount, 0)
                    AS payoutCount,

                COALESCE(s.cancellationCount, 0)
                    AS cancellationCount,

                COALESCE(s.refundCount, 0)
                    AS refundCount,

                s.authorizedAtUtc,
                s.settledAtUtc,
                s.courierPaidAtUtc,
                s.authorizationCancelledAtUtc,
                s.paymentRefundedAtUtc,

                s.authorizationSequence,
                s.settlementSequence,
                s.payoutSequence,
                s.cancellationSequence,
                s.refundSequence,

                s.minPaymentMerchantId,
                s.maxPaymentMerchantId,

                COALESCE(s.isPaymentOutcomeUncertain, 0)
                    AS isPaymentOutcomeUncertain,

                COALESCE(s.hasAttemptInconsistency, 0)
                    AS hasAttemptInconsistency

            FROM PaymentTerms AS pt

            LEFT JOIN PaymentMethodState AS pm
                ON pm.negotiationId = pt.negotiationId

            LEFT JOIN AttemptSummary AS s
                ON s.negotiationId = pt.negotiationId
        ),

        -- 9. Validation of the complete payment plan

        EvaluatedPaymentState AS
        (
            SELECT
                f.*,

                CASE
                    -- Missing or ambiguous financial terms

                    WHEN f.relevantCommissionRate IS NULL
                        OR f.commissionAmount IS NULL
                        OR f.finalPriceWithCommission IS NULL
                    THEN 1

                    -- Invalid individual attempts

                    WHEN f.hasAttemptInconsistency = 1
                    THEN 1

                    -- Repeated successful operations

                    WHEN f.authorizationCount > 1
                        OR f.settlementCount > 1
                        OR f.payoutCount > 1
                        OR f.cancellationCount > 1
                        OR f.refundCount > 1
                    THEN 1

                    -- Settlement without prior authorization

                    WHEN f.settlementCount > 0
                        AND
                        (
                            f.authorizationCount = 0
                            OR f.settlementSequence <
                                f.authorizationSequence
                        )
                    THEN 1

                    -- Payout without prior settlement

                    WHEN f.payoutCount > 0
                        AND
                        (
                            f.settlementCount = 0
                            OR f.payoutSequence <
                                f.settlementSequence
                        )
                    THEN 1

                    -- Cancellation without prior authorization

                    WHEN f.cancellationCount > 0
                        AND
                        (
                            f.authorizationCount = 0
                            OR f.cancellationSequence <
                                f.authorizationSequence
                        )
                    THEN 1

                    -- Refund without prior settlement

                    WHEN f.refundCount > 0
                        AND
                        (
                            f.settlementCount = 0
                            OR f.refundSequence <
                                f.settlementSequence
                        )
                    THEN 1

                    -- Mutually exclusive payment branches

                    WHEN f.cancellationCount > 0
                        AND f.settlementCount > 0
                    THEN 1

                    WHEN f.refundCount > 0
                        AND f.payoutCount > 0
                    THEN 1

                    -- Different merchants within the customer payment

                    WHEN f.minPaymentMerchantId <>
                        f.maxPaymentMerchantId
                    THEN 1

                    ELSE 0
                END AS hasPaymentInconsistency

            FROM PaymentFacts AS f
        )

        -- 10. Public view contract

        SELECT
            f.negotiationId,
            f.finalPriceWithoutCommission,
            f.currency,
            f.relevantCommissionRate,
            f.commissionAmount,
            f.finalPriceWithCommission,

            CAST
            (
                f.isDeliveryRequesterPaymentMethodSelected AS BIT
            ) AS isDeliveryRequesterPaymentMethodSelected,

            CAST
            (
                f.isDelivererPaymentMethodSelected AS BIT
            ) AS isDelivererPaymentMethodSelected,

            CAST
            (
                CASE WHEN f.authorizationCount > 0
                    THEN 1 ELSE 0 END AS BIT
            ) AS isAuthorizationSucceeded,

            CAST
            (
                CASE WHEN f.settlementCount > 0
                    THEN 1 ELSE 0 END AS BIT
            ) AS isSettlementSucceeded,

            CAST
            (
                CASE WHEN f.payoutCount > 0
                    THEN 1 ELSE 0 END AS BIT
            ) AS isCourierPayoutSucceeded,

            CAST
            (
                CASE WHEN f.cancellationCount > 0
                    THEN 1 ELSE 0 END AS BIT
            ) AS isAuthorizationCancellationSucceeded,

            CAST
            (
                CASE WHEN f.refundCount > 0
                    THEN 1 ELSE 0 END AS BIT
            ) AS isPaymentRefundSucceeded,

            f.authorizedAtUtc,
            f.settledAtUtc,
            f.courierPaidAtUtc,
            f.authorizationCancelledAtUtc,
            f.paymentRefundedAtUtc,

            lastAttempt.attemptId AS lastAttemptId,
            lastAttempt.operationCode AS lastOperationCode,
            lastAttempt.attemptStatusCode AS lastAttemptStatusCode,
            lastAttempt.createdAtUtc AS lastAttemptAtUtc,

            CAST
            (
                f.isPaymentOutcomeUncertain AS BIT
            ) AS isPaymentOutcomeUncertain,

            CAST
            (
                f.hasPaymentInconsistency AS BIT
            ) AS hasPaymentInconsistency,

            CAST
            (
                CASE
                    WHEN f.hasPaymentInconsistency = 1
                        OR f.isPaymentOutcomeUncertain = 1
                        OR f.cancelledAtUtc IS NOT NULL
                    THEN NULL

                    WHEN f.cancellationCount > 0
                        OR f.refundCount > 0
                        OR f.payoutCount > 0
                    THEN NULL

                    WHEN f.authorizationCount = 0
                    THEN ''Authorization''

                    WHEN f.settlementCount > 0
                    THEN settlementType.nextOperationCode

                    WHEN f.authorizationCount > 0
                    THEN authorizationType.nextOperationCode

                    ELSE NULL
                END

                AS VARCHAR(64)

            ) AS nextPaymentOperationCode

        FROM EvaluatedPaymentState AS f

        LEFT JOIN dbo.PaymentOperationType AS authorizationType
            ON authorizationType.operationCode = ''Authorization''

        LEFT JOIN dbo.PaymentOperationType AS settlementType
            ON settlementType.operationCode = ''Settlement''

        OUTER APPLY
        (
            SELECT TOP (1)
                a.attemptId,
                a.operationCode,
                a.attemptStatusCode,
                a.createdAtUtc

            FROM dbo.WFPOperationAttempt AS a

            WHERE a.negotiationId = f.negotiationId

            ORDER BY
                a.createdAtUtc DESC,
                a.attemptId DESC

        ) AS lastAttempt;
    ';

SET @phase=N'dbo.vCollaborativeDealDetails';
EXEC sys.sp_executesql N'
        ALTER   VIEW dbo.vCollaborativeDealDetails
        AS

        /* =====================================================
           1. Composition of negotiation, terms and subsystem facts
           ===================================================== */

        WITH DealFacts AS
        (
            SELECT

                -- Identification and interaction context

                n.negotiationId,
                n.interactionContextId,
                i.delivererIntentId,
                i.deliveryRequesterIntentId,
                di.authorDelivererUserId,
                ri.authorDeliveryRequesterUserId,

                -- Negotiation and acceptance

                n.createdAtUtc,
                r.revisionId AS latestRevisionId,

                ISNULL(
                    r.revisionNumber,
                    CONVERT(BIGINT, 0)
                ) AS termsRevision,

                r.createdAtUtc AS lastProposedAtUtc,
                r.authorUserId AS lastProposedByUserId,

                CAST
                (
                    CASE
                        WHEN d.negotiationId IS NOT NULL
                            OR r.authorUserId =
                                di.authorDelivererUserId
                        THEN 1 ELSE 0
                    END AS BIT
                ) AS delivererAccepted,

                CAST
                (
                    CASE
                        WHEN d.negotiationId IS NOT NULL
                            OR r.authorUserId =
                                ri.authorDeliveryRequesterUserId
                        THEN 1 ELSE 0
                    END AS BIT
                ) AS deliveryRequesterAccepted,

                d.agreedAtUtc,

                CAST
                (
                    CASE
                        WHEN d.negotiationId IS NOT NULL
                        THEN 1 ELSE 0
                    END AS BIT
                ) AS isAgreed,

                -- Current or permanently agreed terms

                CASE
                    WHEN d.negotiationId IS NOT NULL
                    THEN d.destinationCoordinates
                    ELSE r.destinationCoordinates
                END AS destinationCoordinates,

                CASE
                    WHEN d.negotiationId IS NOT NULL
                    THEN d.receivingCoordinates
                    ELSE r.receivingCoordinates
                END AS receivingCoordinates,

                CASE
                    WHEN d.negotiationId IS NOT NULL
                    THEN d.finalPriceWithoutCommission
                    ELSE r.finalPriceWithoutCommission
                END AS finalPriceWithoutCommission,

                ISNULL(
                    d.currency,
                    CONVERT(CHAR(3), ''UAH'')
                ) AS currency,

                CASE
                    WHEN d.negotiationId IS NOT NULL
                    THEN d.senderParticipantId
                    ELSE r.senderParticipantId
                END AS senderParticipantId,

                CASE
                    WHEN d.negotiationId IS NOT NULL
                    THEN d.receiverParticipantId
                    ELSE r.receiverParticipantId
                END AS receiverParticipantId,

                d.orderReference,

                -- Delivery participants

                participants.senderParticipantStatusCode,
                participants.receiverParticipantStatusCode,

                CAST
                (
                    CASE
                        WHEN participants.senderCount = 1
                            AND participants.receiverCount = 1
                            AND participants.senderParticipantStatusCode =
                                ''Active''
                            AND participants.receiverParticipantStatusCode =
                                ''Active''
                        THEN 1 ELSE 0
                    END AS BIT
                ) AS areDeliveryParticipantsActive,

                -- Physical delivery

                ISNULL(
                    delivery.isHandoverConfirmed, 0
                ) AS isHandoverConfirmed,

                delivery.handoverConfirmedAtUtc,
                delivery.handoverConfirmedByUserId,

                ISNULL(
                    delivery.isDeliveryConfirmed, 0
                ) AS isDeliveryConfirmed,

                delivery.deliveryConfirmedAtUtc,
                delivery.deliveryConfirmedByUserId,

                -- Financial state

                payment.relevantCommissionRate,
                payment.commissionAmount,
                payment.finalPriceWithCommission,

                ISNULL(
                    payment.isDeliveryRequesterPaymentMethodSelected, 0
                ) AS isDeliveryRequesterPaymentMethodSelected,

                ISNULL(
                    payment.isDelivererPaymentMethodSelected, 0
                ) AS isDelivererPaymentMethodSelected,

                ISNULL(
                    payment.isAuthorizationSucceeded, 0
                ) AS isAuthorizationSucceeded,

                ISNULL(
                    payment.isSettlementSucceeded, 0
                ) AS isSettlementSucceeded,

                ISNULL(
                    payment.isCourierPayoutSucceeded, 0
                ) AS isCourierPayoutSucceeded,

                ISNULL(
                    payment.isAuthorizationCancellationSucceeded, 0
                ) AS isAuthorizationCancellationSucceeded,

                ISNULL(
                    payment.isPaymentRefundSucceeded, 0
                ) AS isPaymentRefundSucceeded,

                ISNULL(
                    payment.isPaymentOutcomeUncertain, 0
                ) AS isPaymentOutcomeUncertain,

                ISNULL(
                    payment.hasPaymentInconsistency, 0
                ) AS hasPaymentInconsistency,

                payment.nextPaymentOperationCode,

                -- Cancellation facts

                n.cancelledAtUtc,
                n.cancelledByUserId,

                -- Internal diagnostic facts

                participants.senderCount,
                participants.receiverCount,

                participants.resolvedSenderParticipantId,
                participants.resolvedReceiverParticipantId,

                delivery.negotiationId AS deliveryStateId,
                payment.negotiationId AS paymentStateId

            FROM dbo.DealNegotiation AS n

            INNER JOIN dbo.InteractionContext AS i
                ON i.interactionContextId = n.interactionContextId

            INNER JOIN dbo.DelivererIntent AS di
                ON di.delivererIntentId = i.delivererIntentId

            INNER JOIN dbo.DeliveryRequesterIntent AS ri
                ON ri.deliveryRequesterIntentId =
                    i.deliveryRequesterIntentId

            LEFT JOIN dbo.vDealRevisionDetails AS r
                ON r.negotiationId = n.negotiationId
                AND r.isLatestRevision = 1

            LEFT JOIN dbo.CollaborativeDeal AS d
                ON d.negotiationId = n.negotiationId

            LEFT JOIN dbo.vDealDeliveryState AS delivery
                ON delivery.negotiationId = n.negotiationId

            LEFT JOIN dbo.vDealPaymentState AS payment
                ON payment.negotiationId = n.negotiationId

            OUTER APPLY
            (
                SELECT

                    COUNT_BIG
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Sender''
                            THEN 1
                        END
                    ) AS senderCount,

                    COUNT_BIG
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Receiver''
                            THEN 1
                        END
                    ) AS receiverCount,

                    MAX
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Sender''
                            THEN p.participantId
                        END
                    ) AS resolvedSenderParticipantId,

                    MAX
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Receiver''
                            THEN p.participantId
                        END
                    ) AS resolvedReceiverParticipantId,

                    MAX
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Sender''
                            THEN p.participantStatusCode
                        END
                    ) AS senderParticipantStatusCode,

                    MAX
                    (
                        CASE
                            WHEN p.participantRoleCode = ''Receiver''
                            THEN p.participantStatusCode
                        END
                    ) AS receiverParticipantStatusCode

                FROM dbo.vDealParticipantDetails AS p

                WHERE p.negotiationId = n.negotiationId

            ) AS participants
        ),

        /* =====================================================
           2. Cross-subsystem consistency
           ===================================================== */

        ValidatedFacts AS
        (
            SELECT
                f.*,

                CAST
                (
                    CASE

                        -- The latest proposal must belong to one
                        -- of the two negotiating parties.

                        WHEN f.latestRevisionId IS NOT NULL
                            AND f.lastProposedByUserId NOT IN
                            (
                                f.authorDelivererUserId,
                                f.authorDeliveryRequesterUserId
                            )
                        THEN 1

                        WHEN f.lastProposedAtUtc < f.createdAtUtc
                        THEN 1

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND f.lastProposedAtUtc >
                                f.cancelledAtUtc
                        THEN 1

                        -- An agreed deal must have all required
                        -- subsystem representations.

                        WHEN f.isAgreed = 1
                            AND
                            (
                                f.latestRevisionId IS NULL
                                OR f.deliveryStateId IS NULL
                                OR f.paymentStateId IS NULL
                                OR f.agreedAtUtc < f.createdAtUtc
                                OR f.lastProposedAtUtc > f.agreedAtUtc
                            )
                        THEN 1

                        -- Participant representation must be unique
                        -- and consistent with the current terms.

                        WHEN f.senderCount > 1
                            OR f.receiverCount > 1
                        THEN 1

                        WHEN f.senderParticipantId IS NOT NULL
                            AND
                            (
                                f.senderCount <> 1
                                OR f.resolvedSenderParticipantId <>
                                    f.senderParticipantId
                                OR f.senderParticipantStatusCode IS NULL
                            )
                        THEN 1

                        WHEN f.receiverParticipantId IS NOT NULL
                            AND
                            (
                                f.receiverCount <> 1
                                OR f.resolvedReceiverParticipantId <>
                                    f.receiverParticipantId
                                OR f.receiverParticipantStatusCode IS NULL
                            )
                        THEN 1

                        -- Physical delivery invariants

                        WHEN f.isHandoverConfirmed = 1
                            AND f.isAuthorizationSucceeded = 0
                        THEN 1

                        WHEN f.isDeliveryConfirmed = 1
                            AND f.isHandoverConfirmed = 0
                        THEN 1

                        WHEN f.isHandoverConfirmed = 1
                            AND
                            (
                                f.handoverConfirmedByUserId IS NULL
                                OR f.handoverConfirmedByUserId <>
                                    f.authorDelivererUserId
                                OR f.handoverConfirmedAtUtc <
                                    f.agreedAtUtc
                            )
                        THEN 1

                        WHEN f.isDeliveryConfirmed = 1
                            AND
                            (
                                f.deliveryConfirmedByUserId IS NULL
                                OR f.deliveryConfirmedByUserId <>
                                    f.authorDelivererUserId
                                OR f.deliveryConfirmedAtUtc <
                                    f.handoverConfirmedAtUtc
                            )
                        THEN 1

                        -- Financial and physical delivery consistency

                        WHEN f.isSettlementSucceeded = 1
                            AND f.isDeliveryConfirmed = 0
                        THEN 1

                        WHEN f.isCourierPayoutSucceeded = 1
                            AND
                            (
                                f.isDeliveryConfirmed = 0
                                OR f.isSettlementSucceeded = 0
                            )
                        THEN 1

                        WHEN f.isAuthorizationCancellationSucceeded = 1
                            AND f.isHandoverConfirmed = 1
                        THEN 1

                        -- Cancellation invariants

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND f.cancelledByUserId NOT IN
                            (
                                f.authorDelivererUserId,
                                f.authorDeliveryRequesterUserId
                            )
                        THEN 1

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND
                            (
                                f.isHandoverConfirmed = 1
                                OR f.isDeliveryConfirmed = 1
                                OR f.isSettlementSucceeded = 1
                                OR f.isCourierPayoutSucceeded = 1
                            )
                        THEN 1

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND f.isAgreed = 1
                            AND f.cancelledAtUtc < f.agreedAtUtc
                        THEN 1

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND f.isAuthorizationSucceeded = 1
                            AND f.isAuthorizationCancellationSucceeded = 0
                        THEN 1

                        ELSE 0

                    END AS BIT
                ) AS hasLocalDealInconsistency

            FROM DealFacts AS f
        ),

        /* =====================================================
           3. Derived lifecycle state
           ===================================================== */

        ClassifiedDeals AS
        (
            SELECT
                f.*,

                CAST
                (
                    CASE

                        -- No reliable lifecycle state can be derived
                        -- from contradictory business facts.

                        WHEN f.hasLocalDealInconsistency = 1
                        THEN NULL

                        -- Properly cancelled negotiation

                        WHEN f.cancelledAtUtc IS NOT NULL
                            AND f.isPaymentOutcomeUncertain = 0
                            AND f.hasPaymentInconsistency = 0
                            AND f.isPaymentRefundSucceeded = 0
                            AND
                            (
                                f.isAuthorizationSucceeded = 0
                                OR
                                f.isAuthorizationCancellationSucceeded = 1
                            )
                        THEN ''Failed''

                        -- Cancellation exists, but its financial
                        -- consequences are not reliably resolved.

                        WHEN f.cancelledAtUtc IS NOT NULL
                        THEN NULL

                        -- Negotiation has not been accepted.

                        WHEN f.isAgreed = 0
                        THEN ''Draft''

                        -- Successful completion

                        WHEN f.isHandoverConfirmed = 1
                            AND f.isDeliveryConfirmed = 1
                            AND f.isAuthorizationSucceeded = 1
                            AND f.isSettlementSucceeded = 1
                            AND f.isCourierPayoutSucceeded = 1
                            AND f.isAuthorizationCancellationSucceeded = 0
                            AND f.isPaymentRefundSucceeded = 0
                            AND f.isPaymentOutcomeUncertain = 0
                            AND f.hasPaymentInconsistency = 0
                        THEN ''Fulfilled''

                        -- Physical delivery completed

                        WHEN f.isDeliveryConfirmed = 1
                        THEN ''AwaitingPayout''

                        -- Physical delivery in progress

                        WHEN f.isHandoverConfirmed = 1
                        THEN ''InTransit''

                        -- Funds have been successfully authorized.

                        WHEN f.isAuthorizationSucceeded = 1
                        THEN ''AwaitingHandover''

                        -- Awaiting selection of payment methods

                        WHEN f.isDeliveryRequesterPaymentMethodSelected = 0
                            OR f.isDelivererPaymentMethodSelected = 0
                        THEN ''AwaitingPaymentMethodSelection''

                        -- Both payment methods are selected.

                        ELSE ''AwaitingPaymentAuthorization''

                    END AS VARCHAR(64)
                ) AS dealExecutionStatusCode

            FROM ValidatedFacts AS f
        ),

        /* =====================================================
           4. Active and finalized lifecycle states
           ===================================================== */

        LifecycleFlags AS
        (
            SELECT
                d.*,

                CAST
                (
                    CASE
                        WHEN d.dealExecutionStatusCode IN
                        (
                            ''Fulfilled'',
                            ''Failed''
                        )
                        THEN 0 ELSE 1
                    END AS BIT
                ) AS isActive,

                CAST
                (
                    CASE
                        WHEN d.dealExecutionStatusCode IN
                        (
                            ''Fulfilled'',
                            ''Failed''
                        )
                        THEN 1 ELSE 0
                    END AS BIT
                ) AS isFinalized

            FROM ClassifiedDeals AS d
        ),

        /* =====================================================
           5. Deal numbering and interaction-level aggregation
           ===================================================== */

        NumberedDeals AS
        (
            SELECT
                d.*,

                ROW_NUMBER() OVER
                (
                    PARTITION BY d.interactionContextId
                    ORDER BY
                        d.createdAtUtc,
                        d.negotiationId
                ) AS dealNumber,

                COUNT_BIG(*) OVER
                (
                    PARTITION BY d.interactionContextId
                ) AS totalDealCount

            FROM LifecycleFlags AS d
        ),

        DealScope AS
        (
            SELECT
                d.*,

                SUM(CONVERT(BIGINT, d.isActive)) OVER
                (
                    PARTITION BY d.interactionContextId
                ) AS activeInteractionDealCount,

                MAX
                (
                    CASE
                        WHEN d.isActive = 1
                        THEN d.dealNumber
                    END
                ) OVER
                (
                    PARTITION BY d.interactionContextId
                ) AS candidateActiveDealNumber,

                -- Detect conflicting reservations of either Order.

                SUM(CONVERT(BIGINT, d.isActive)) OVER
                (
                    PARTITION BY d.delivererIntentId
                ) AS activeDelivererDealCount,

                SUM(CONVERT(BIGINT, d.isActive)) OVER
                (
                    PARTITION BY d.deliveryRequesterIntentId
                ) AS activeRequesterDealCount,

                SUM
                (
                    CONVERT
                    (
                        BIGINT,
                        CASE
                            WHEN d.dealExecutionStatusCode = ''Fulfilled''
                            THEN 1 ELSE 0
                        END
                    )
                ) OVER
                (
                    PARTITION BY d.delivererIntentId
                ) AS fulfilledDelivererDealCount,

                SUM
                (
                    CONVERT
                    (
                        BIGINT,
                        CASE
                            WHEN d.dealExecutionStatusCode = ''Fulfilled''
                            THEN 1 ELSE 0
                        END
                    )
                ) OVER
                (
                    PARTITION BY d.deliveryRequesterIntentId
                ) AS fulfilledRequesterDealCount

            FROM NumberedDeals AS d
        ),

        /* =====================================================
           6. Global deal consistency
           ===================================================== */

        DealDiagnostics AS
        (
            SELECT
                d.*,

                CAST
                (
                    CASE

                        WHEN d.hasLocalDealInconsistency = 1
                        THEN 1

                        -- Multiple active deals must not reserve
                        -- the same Order.

                        WHEN d.isActive = 1
                            AND
                            (
                                d.activeInteractionDealCount > 1
                                OR d.activeDelivererDealCount > 1
                                OR d.activeRequesterDealCount > 1
                                OR d.fulfilledDelivererDealCount > 0
                                OR d.fulfilledRequesterDealCount > 0
                            )
                        THEN 1

                        -- An Order must not be consumed twice.

                        WHEN d.dealExecutionStatusCode = ''Fulfilled''
                            AND
                            (
                                d.fulfilledDelivererDealCount > 1
                                OR d.fulfilledRequesterDealCount > 1
                            )
                        THEN 1

                        ELSE 0

                    END AS BIT
                ) AS hasDealInconsistency

            FROM DealScope AS d
        ),

        ExecutionState AS
        (
            SELECT
                d.*,

                CAST
                (
                    CASE

                        WHEN d.hasDealInconsistency = 1
                            OR d.hasPaymentInconsistency = 1
                            OR d.isPaymentOutcomeUncertain = 1
                            OR d.dealExecutionStatusCode IS NULL
                        THEN 1

                        -- Reversal operations terminate the normal
                        -- financial execution scenario.

                        WHEN d.isFinalized = 0
                            AND
                            (
                                d.isAuthorizationCancellationSucceeded = 1
                                OR d.isPaymentRefundSucceeded = 1
                            )
                        THEN 1

                        ELSE 0

                    END AS BIT
                ) AS isExecutionBlocked

            FROM DealDiagnostics AS d
        )

        /* =====================================================
           7. Public contract: 55 columns
           ===================================================== */

        SELECT

            -- Identification and context: 6

            negotiationId,
            interactionContextId,
            delivererIntentId,
            deliveryRequesterIntentId,
            authorDelivererUserId,
            authorDeliveryRequesterUserId,

            -- Negotiation and acceptance: 9

            createdAtUtc,
            latestRevisionId,
            termsRevision,
            lastProposedAtUtc,
            lastProposedByUserId,
            delivererAccepted,
            deliveryRequesterAccepted,
            agreedAtUtc,
            isAgreed,

            -- Terms: 7

            destinationCoordinates,
            receivingCoordinates,
            finalPriceWithoutCommission,
            currency,
            senderParticipantId,
            receiverParticipantId,
            orderReference,

            -- Delivery participants: 3

            senderParticipantStatusCode,
            receiverParticipantStatusCode,
            areDeliveryParticipantsActive,

            -- Physical delivery: 6

            isHandoverConfirmed,
            handoverConfirmedAtUtc,
            handoverConfirmedByUserId,
            isDeliveryConfirmed,
            deliveryConfirmedAtUtc,
            deliveryConfirmedByUserId,

            -- Financial state: 13

            relevantCommissionRate,
            commissionAmount,
            finalPriceWithCommission,
            isDeliveryRequesterPaymentMethodSelected,
            isDelivererPaymentMethodSelected,
            isAuthorizationSucceeded,
            isSettlementSucceeded,
            isCourierPayoutSucceeded,
            isAuthorizationCancellationSucceeded,
            isPaymentRefundSucceeded,
            isPaymentOutcomeUncertain,
            hasPaymentInconsistency,

            CASE
                WHEN isExecutionBlocked = 1
                    OR isFinalized = 1
                THEN NULL
                ELSE nextPaymentOperationCode
            END AS nextPaymentOperationCode,

            -- Lifecycle state: 7

            dealExecutionStatusCode,
            isActive,
            isFinalized,
            cancelledAtUtc,
            cancelledByUserId,
            hasDealInconsistency,
            isExecutionBlocked,

            -- Interaction-level deal iterations: 4

            dealNumber,
            totalDealCount,

            CAST
            (
                CASE
                    WHEN dealNumber = totalDealCount
                    THEN 1 ELSE 0
                END AS BIT
            ) AS isLatestDeal,

            CASE
                WHEN activeInteractionDealCount = 1
                THEN candidateActiveDealNumber
                ELSE NULL
            END AS activeDealNumber

        FROM ExecutionState;
    ';

SET @phase=N'dbo.vDealPaymentReversalDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vDealPaymentReversalDetails

AS

    SELECT

        -- Reversal attempt

        r.attemptId AS reversalAttemptId,
        r.negotiationId,

        r.operationCode,
        r.attemptStatusCode,

        r.createdAtUtc,
        r.responseReceivedAtUtc,

        r.merchantAccountId,
        r.orderReference,

        r.requestedAmount,
        r.confirmedAmount,
        r.currency,

        r.wfpTransactionStatus,
        r.wfpReasonCode,
        r.wfpReason,


        -- Original payment attempt

        CASE

            WHEN r.operationCode =
                 ''AuthorizationCancellation''

                THEN ''Authorization''

            WHEN r.operationCode =
                 ''PaymentRefund''

                THEN ''Settlement''

        END AS originalOperationCode,


        original.attemptId AS originalAttemptId,

        original.createdAtUtc
            AS originalAttemptAtUtc,

        original.confirmedAmount
            AS originalConfirmedAmount,

        original.merchantAccountId
            AS originalMerchantAccountId,

        candidates.originalAttemptCount,


        -- Original payment identification

        CAST
        (
            CASE

                WHEN candidates.originalAttemptCount = 1
                    THEN 1
                ELSE 0

            END AS BIT

        ) AS isOriginalAttemptResolved,


        -- Merchant, currency and reference consistency

        CAST
        (
            CASE

                WHEN original.attemptId IS NOT NULL

                 AND original.merchantAccountId =
                     r.merchantAccountId

                 AND original.currency =
                     r.currency

                 AND original.orderReference
                     COLLATE Latin1_General_100_BIN2 =
                     r.orderReference
                     COLLATE Latin1_General_100_BIN2

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS isOriginalContextConsistent,


        -- Full reversal amount validation

        CAST
        (
            CASE

                WHEN original.attemptId IS NOT NULL

                 AND r.requestedAmount =
                     original.confirmedAmount

                 AND
                 (
                     r.confirmedAmount IS NULL

                     OR r.confirmedAmount =
                        original.confirmedAmount

                     OR
                     (
                         r.attemptStatusCode =
                             ''ProviderRejected''

                         AND r.confirmedAmount = 0
                     )
                 )

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS isReversalAmountConsistent,


        -- Current payment state

        p.isAuthorizationCancellationSucceeded,
        p.isPaymentRefundSucceeded,

        p.isPaymentOutcomeUncertain,
        p.hasPaymentInconsistency


    FROM dbo.WFPOperationAttempt AS r

    JOIN dbo.CollaborativeDeal AS d

        ON d.negotiationId = r.negotiationId

    JOIN dbo.vDealPaymentState AS p

        ON p.negotiationId = r.negotiationId


    --------------------------------------------------
    -- Find an unambiguous successful original attempt
    --------------------------------------------------

    OUTER APPLY
    (
        SELECT

            COUNT_BIG(*) AS originalAttemptCount,

            MIN(a.attemptId) AS candidateAttemptId

        FROM dbo.WFPOperationAttempt AS a

        WHERE a.negotiationId = r.negotiationId

          AND
          (
              a.createdAtUtc < r.createdAtUtc

              OR
              (
                  a.createdAtUtc = r.createdAtUtc
                  AND a.attemptId < r.attemptId
              )
          )

          AND
          (
              (
                  r.operationCode =
                      ''AuthorizationCancellation''

                  AND a.operationCode =
                      ''Authorization''

                  AND UPPER(TRIM(a.wfpOperationType))
                      IN (''AUTH'', ''CHARGE'', ''PURCHASE'')

                  AND UPPER(TRIM(a.wfpTransactionStatus)) =
                      ''WAITINGAUTHCOMPLETE''
              )

              OR

              (
                  r.operationCode =
                      ''PaymentRefund''

                  AND a.operationCode =
                      ''Settlement''

                  AND UPPER(TRIM(a.wfpOperationType)) =
                      ''SETTLE''

                  AND UPPER(TRIM(a.wfpTransactionStatus)) =
                      ''APPROVED''
              )
          )

          AND a.attemptStatusCode = ''Succeeded''

          AND a.wfpReasonCode = 1100

          AND a.requestedAmount =
              p.finalPriceWithCommission

          AND a.confirmedAmount =
              p.finalPriceWithCommission

          AND a.currency = d.currency

          AND a.orderReference
              COLLATE Latin1_General_100_BIN2 =
              d.orderReference
              COLLATE Latin1_General_100_BIN2

    ) AS candidates


    LEFT JOIN dbo.WFPOperationAttempt AS original

        ON original.attemptId =
           candidates.candidateAttemptId

       AND candidates.originalAttemptCount = 1


    WHERE r.operationCode IN
    (
        ''AuthorizationCancellation'',
        ''PaymentRefund''
    );

';

SET @phase=N'dbo.vDealReviewEligibility';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vDealReviewEligibility

AS

    WITH ReviewScope AS
    (
        SELECT
            d.negotiationId,
            d.interactionContextId,

            d.dealExecutionStatusCode,
            d.isAgreed,
            d.isFinalized,
            d.isExecutionBlocked,

            p.authorUserId,
            p.targetUserId,

            p.authorRoleCode,
            p.targetRoleCode

        FROM dbo.vCollaborativeDealDetails AS d

        CROSS APPLY
        (
            VALUES

            (
                d.authorDelivererUserId,
                d.authorDeliveryRequesterUserId,

                ''Deliverer'',
                ''DeliveryRequester''
            ),

            (
                d.authorDeliveryRequesterUserId,
                d.authorDelivererUserId,

                ''DeliveryRequester'',
                ''Deliverer''
            )

        ) AS p
        (
            authorUserId,
            targetUserId,
            authorRoleCode,
            targetRoleCode
        )

        WHERE d.isAgreed = 1
    )

    SELECT

        s.negotiationId,
        s.interactionContextId,

        s.dealExecutionStatusCode,

        s.authorUserId,
        s.authorRoleCode,

        s.targetUserId,
        s.targetRoleCode,

        r.reviewId,

        CAST
        (
            CASE
                WHEN r.reviewId IS NOT NULL
                THEN 1 ELSE 0
            END AS BIT
        ) AS hasReview,

        CAST
        (
            CASE

                WHEN s.dealExecutionStatusCode =
                     ''Fulfilled''

                 AND s.isFinalized = 1
                 AND s.isExecutionBlocked = 0

                 AND s.authorUserId <>
                     s.targetUserId

                 AND u.isBlocked = 0

                 AND r.reviewId IS NULL

                THEN 1

                ELSE 0

            END AS BIT
        ) AS canCreateReview

    FROM ReviewScope AS s

    JOIN dbo.UserAccount AS u

        ON u.userId = s.authorUserId

    LEFT JOIN dbo.ReviewToUser AS r

        ON r.negotiationId = s.negotiationId

       AND r.authorUserId = s.authorUserId;

';

SET @phase=N'dbo.vDelivererIntentDetails';
EXEC sys.sp_executesql N'
ALTER   VIEW dbo.vDelivererIntentDetails
AS
SELECT
    d.delivererIntentId,
    d.authorDelivererUserId,
    d.startingCoordinates,
    d.endCoordinates,
    d.availableMaxWeight,
    d.availableMaxLength,
    d.availableMaxDepth,
    d.availableMaxHeight,
    d.minRewardReceived,
    d.maxRewardReceived,
    d.departureTimeAtUtc,
    d.createdAtUtc,
    d.orderStatusCode,
    d.validFrom,
    d.validTo,

    interactions.totalInteractionCount,
    interactions.unilateralInteractionCount,
    interactions.mutualInteractionCount,
    interactions.rejectedInteractionCount,

    deals.totalDealCount,
    deals.activeDealCount,
    deals.fulfilledDealCount,

    latestDeal.negotiationId AS lastDealId,
    latestDeal.dealExecutionStatusCode
        AS lastDealExecutionStatusCode,
    latestDeal.createdAtUtc AS lastDealCreatedAtUtc,

    activeDeal.negotiationId AS activeDealId,
    activeDeal.dealExecutionStatusCode
        AS activeDealExecutionStatusCode,

    CAST(
        CASE
            WHEN d.orderStatusCode = ''Published''
             AND deals.activeDealCount = 0
             AND deals.fulfilledDealCount = 0
            THEN 1 ELSE 0
        END AS BIT
    ) AS isAvailableAsTarget,

    CAST(
        CASE
            WHEN d.orderStatusCode IN (''Private'', ''Published'')
             AND deals.activeDealCount = 0
             AND deals.fulfilledDealCount = 0
            THEN 1 ELSE 0
        END AS BIT
    ) AS isAvailableAsInitiator

FROM dbo.DelivererIntent AS d

OUTER APPLY
(
    SELECT
        COUNT_BIG(*) AS totalInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Unilateral''
                THEN 1
            END
        ) AS unilateralInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Mutual''
                THEN 1
            END
        ) AS mutualInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Rejected''
                THEN 1
            END
        ) AS rejectedInteractionCount

    FROM dbo.InteractionContext AS ic
    WHERE ic.delivererIntentId = d.delivererIntentId
) AS interactions

OUTER APPLY
(
    SELECT
        COUNT_BIG(*) AS totalDealCount,

        COUNT_BIG(
            CASE
                WHEN cd.isActive = 1
                THEN 1
            END
        ) AS activeDealCount,

        COUNT_BIG(
            CASE
                WHEN cd.dealExecutionStatusCode = ''Fulfilled''
                THEN 1
            END
        ) AS fulfilledDealCount

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.delivererIntentId = d.delivererIntentId
) AS deals

OUTER APPLY
(
    SELECT TOP (1)
        cd.negotiationId,
        cd.dealExecutionStatusCode,
        cd.createdAtUtc

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.delivererIntentId = d.delivererIntentId

    ORDER BY
        cd.createdAtUtc DESC,
        cd.negotiationId DESC
) AS latestDeal

OUTER APPLY
(
    SELECT TOP (1)
        cd.negotiationId,
        cd.dealExecutionStatusCode

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.delivererIntentId = d.delivererIntentId
      AND cd.isActive = 1

    ORDER BY
        cd.createdAtUtc DESC,
        cd.negotiationId DESC
) AS activeDeal;';

SET @phase=N'dbo.vDeliveryRequesterIntentDetails';
EXEC sys.sp_executesql N'
ALTER   VIEW dbo.vDeliveryRequesterIntentDetails
AS
SELECT
    r.deliveryRequesterIntentId,
    r.authorDeliveryRequesterUserId,
    r.deliveryRequesterShipmentId,
    r.receivingCoordinates,
    r.destinationCoordinates,
    r.minPriceWithoutCommission,
    r.maxPriceWithoutCommission,
    r.createdAtUtc,
    r.orderStatusCode,
    r.validFrom,
    r.validTo,

    s.shipmentName,
    s.shipmentDescription,
    s.shipmentWeight,
    s.shipmentLength,
    s.shipmentDepth,
    s.shipmentHeight,

    interactions.totalInteractionCount,
    interactions.unilateralInteractionCount,
    interactions.mutualInteractionCount,
    interactions.rejectedInteractionCount,

    deals.totalDealCount,
    deals.activeDealCount,
    deals.fulfilledDealCount,

    latestDeal.negotiationId AS lastDealId,
    latestDeal.dealExecutionStatusCode
        AS lastDealExecutionStatusCode,
    latestDeal.createdAtUtc AS lastDealCreatedAtUtc,

    activeDeal.negotiationId AS activeDealId,
    activeDeal.dealExecutionStatusCode
        AS activeDealExecutionStatusCode,

    CAST(
        CASE
            WHEN r.orderStatusCode = ''Published''
             AND deals.activeDealCount = 0
             AND deals.fulfilledDealCount = 0
            THEN 1 ELSE 0
        END AS BIT
    ) AS isAvailableAsTarget,

    CAST(
        CASE
            WHEN r.orderStatusCode IN (''Private'', ''Published'')
             AND deals.activeDealCount = 0
             AND deals.fulfilledDealCount = 0
            THEN 1 ELSE 0
        END AS BIT
    ) AS isAvailableAsInitiator

FROM dbo.DeliveryRequesterIntent AS r

INNER JOIN dbo.DeliveryRequesterShipment AS s
    ON s.deliveryRequesterShipmentId =
       r.deliveryRequesterShipmentId

OUTER APPLY
(
    SELECT
        COUNT_BIG(*) AS totalInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Unilateral''
                THEN 1
            END
        ) AS unilateralInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Mutual''
                THEN 1
            END
        ) AS mutualInteractionCount,

        COUNT_BIG(
            CASE
                WHEN ic.interactionStatusCode = ''Rejected''
                THEN 1
            END
        ) AS rejectedInteractionCount

    FROM dbo.InteractionContext AS ic
    WHERE ic.deliveryRequesterIntentId =
          r.deliveryRequesterIntentId
) AS interactions

OUTER APPLY
(
    SELECT
        COUNT_BIG(*) AS totalDealCount,

        COUNT_BIG(
            CASE
                WHEN cd.isActive = 1
                THEN 1
            END
        ) AS activeDealCount,

        COUNT_BIG(
            CASE
                WHEN cd.dealExecutionStatusCode = ''Fulfilled''
                THEN 1
            END
        ) AS fulfilledDealCount

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.deliveryRequesterIntentId =
          r.deliveryRequesterIntentId
) AS deals

OUTER APPLY
(
    SELECT TOP (1)
        cd.negotiationId,
        cd.dealExecutionStatusCode,
        cd.createdAtUtc

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.deliveryRequesterIntentId =
          r.deliveryRequesterIntentId

    ORDER BY
        cd.createdAtUtc DESC,
        cd.negotiationId DESC
) AS latestDeal

OUTER APPLY
(
    SELECT TOP (1)
        cd.negotiationId,
        cd.dealExecutionStatusCode

    FROM dbo.InteractionContext AS ic
    INNER JOIN dbo.vCollaborativeDealDetails AS cd
        ON cd.interactionContextId = ic.interactionContextId

    WHERE ic.deliveryRequesterIntentId =
          r.deliveryRequesterIntentId
      AND cd.isActive = 1

    ORDER BY
        cd.createdAtUtc DESC,
        cd.negotiationId DESC
) AS activeDeal;';

SET @phase=N'dbo.vInteractionContextDetails';
EXEC sys.sp_executesql N'
ALTER   VIEW dbo.vInteractionContextDetails
AS
SELECT
    ic.interactionContextId,
    ic.interactionStartAtUtc,
    ic.delivererIntentId,
    ic.deliveryRequesterIntentId,
    ic.requestInitiatorCode,
    ic.interactionStatusCode,

    [policy].maxNumberMessages,
    [policy].policyStatusDescription,

    [policy].validFrom AS policyValidFrom,
    [policy].validTo AS policyValidTo,

    [messages].messageCount,

    [archive].isArchived,

    CAST(
        CASE
            -- Архівна взаємодія.
            WHEN [archive].isArchived = 1
                THEN 0

            -- Немає відповідної політики.
            WHEN [policy].interactionStatusCode IS NULL
                THEN 0

            -- Політика без обмеження кількості.
            WHEN [policy].maxNumberMessages IS NULL
                THEN 1

            -- Ліміт повідомлень ще не вичерпаний.
            WHEN [messages].messageCount <
                 [policy].maxNumberMessages
                THEN 1

            ELSE 0
        END AS BIT
    ) AS canSendMessage

FROM dbo.InteractionContext AS ic

/*
    Історична політика чату.

    Використовується версія політики,
    яка діяла на момент створення взаємодії.
*/

LEFT JOIN dbo.ChatAccessPolicy
    FOR SYSTEM_TIME ALL AS [policy]
    ON [policy].interactionStatusCode =
       ic.interactionStatusCode
    AND ic.interactionStartAtUtc >= [policy].validFrom
    AND ic.interactionStartAtUtc < [policy].validTo

/*
    Загальна кількість повідомлень взаємодії.
*/

OUTER APPLY
(
    SELECT
        COUNT_BIG(*) AS messageCount

    FROM dbo.UserMessage AS um

    WHERE um.interactionContextId =
          ic.interactionContextId
) AS [messages]

/*
    Обчислювана архівність взаємодії.

    Взаємодія стає архівною, якщо хоча б один
    пов''язаний Order має виконану угоду,
    яка належить іншій взаємодії.

    Виконання угоди всередині поточної
    взаємодії не архівує її автоматично.

    Failed та активні угоди в інших взаємодіях
    не спричиняють архівацію.
*/

CROSS APPLY
(
    SELECT
        CAST(
            CASE
                WHEN EXISTS
                (
                    SELECT 1

                    FROM dbo.InteractionContext AS related

                    INNER JOIN dbo.vCollaborativeDealDetails AS cd
                        ON cd.interactionContextId =
                           related.interactionContextId

                    WHERE
                        related.interactionContextId <>
                            ic.interactionContextId

                        AND
                        (
                            related.delivererIntentId =
                                ic.delivererIntentId

                            OR

                            related.deliveryRequesterIntentId =
                                ic.deliveryRequesterIntentId
                        )

                        AND cd.dealExecutionStatusCode =
                            ''Fulfilled''
                )
                THEN 1
                ELSE 0
            END AS BIT
        ) AS isArchived
) AS [archive];';

SET @phase=N'dbo.vUserDealActivity';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserDealActivity

AS

    SELECT

        p.userId,
        p.roleCode,
        p.counterpartyUserId,

        d.negotiationId,
        d.interactionContextId,

        d.delivererIntentId,
        d.deliveryRequesterIntentId,

        d.createdAtUtc,
        d.agreedAtUtc,
        d.cancelledAtUtc,

        d.dealExecutionStatusCode,

        d.isAgreed,
        d.isActive,
        d.isFinalized,

        d.isHandoverConfirmed,
        d.handoverConfirmedAtUtc,

        d.isDeliveryConfirmed,
        d.deliveryConfirmedAtUtc,

        d.receivingCoordinates,
        d.destinationCoordinates,

        d.hasDealInconsistency,
        d.hasPaymentInconsistency,
        d.isExecutionBlocked

    FROM dbo.vCollaborativeDealDetails AS d

    CROSS APPLY
    (
        VALUES
        (
            d.authorDelivererUserId,
            CONVERT(VARCHAR(64), ''Deliverer''),
            d.authorDeliveryRequesterUserId
        ),
        (
            d.authorDeliveryRequesterUserId,
            CONVERT(VARCHAR(64), ''DeliveryRequester''),
            d.authorDelivererUserId
        )

    ) AS p
    (
        userId,
        roleCode,
        counterpartyUserId
    );

';

SET @phase=N'dbo.vUserGeographicActivity';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserGeographicActivity

AS

    --------------------------------------------------
    -- 1. Підтверджені точки фізичної доставки
    --------------------------------------------------

    WITH ActivityPoints AS
    (
        SELECT

            userId,
            roleCode,
            negotiationId,

            receivingCoordinates AS coordinates

        FROM dbo.vUserDealActivity

        WHERE isHandoverConfirmed = 1
          AND receivingCoordinates IS NOT NULL

        UNION ALL

        SELECT

            userId,
            roleCode,
            negotiationId,

            destinationCoordinates

        FROM dbo.vUserDealActivity

        WHERE isDeliveryConfirmed = 1
          AND destinationCoordinates IS NOT NULL
    ),


    --------------------------------------------------
    -- 2. Групування координат у географічні комірки
    --------------------------------------------------

    GeographicCells AS
    (
        SELECT

            p.userId,
            s.roleCode,
            p.negotiationId,

            CONVERT
            (
                DECIMAL(9,2),
                ROUND(p.coordinates.Lat, 2)

            ) AS latitude,

            CONVERT
            (
                DECIMAL(9,2),
                ROUND(p.coordinates.Long, 2)

            ) AS longitude

        FROM ActivityPoints AS p

        CROSS APPLY
        (
            VALUES
                (p.roleCode),
                (CONVERT(VARCHAR(64), ''All''))

        ) AS s(roleCode)
    ),


    --------------------------------------------------
    -- 3. Агрегація активності
    --------------------------------------------------

    GeographicAggregation AS
    (
        SELECT

            userId,
            roleCode,

            latitude,
            longitude,

            COUNT_BIG(*) AS activityPointCount,

            COUNT_BIG(DISTINCT negotiationId)
                AS distinctDealCount

        FROM GeographicCells

        WHERE latitude IS NOT NULL
          AND longitude IS NOT NULL

        GROUP BY

            userId,
            roleCode,

            latitude,
            longitude
    )


    --------------------------------------------------
    -- 4. Результуюча географічна статистика
    --------------------------------------------------

    SELECT

        userId,
        roleCode,

        latitude,
        longitude,

        geography::Point
        (
            CONVERT(FLOAT, latitude),
            CONVERT(FLOAT, longitude),
            4326

        ) AS cellCenterCoordinates,

        activityPointCount,
        distinctDealCount,

        DENSE_RANK() OVER
        (
            PARTITION BY
                userId,
                roleCode

            ORDER BY
                activityPointCount DESC,
                distinctDealCount DESC

        ) AS activityRank

    FROM GeographicAggregation;

';

SET @phase=N'dbo.vUserInteractionActivity';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserInteractionActivity

AS

    SELECT

        p.userId,
        p.roleCode,
        p.counterpartyUserId,

        i.interactionContextId,
        i.interactionStartAtUtc,

        i.interactionStatusCode,

        i.delivererIntentId,
        i.deliveryRequesterIntentId

    FROM dbo.InteractionContext AS i

    JOIN dbo.DelivererIntent AS di
        ON di.delivererIntentId =
           i.delivererIntentId

    JOIN dbo.DeliveryRequesterIntent AS ri
        ON ri.deliveryRequesterIntentId =
           i.deliveryRequesterIntentId

    CROSS APPLY
    (
        VALUES
        (
            di.authorDelivererUserId,
            CONVERT(VARCHAR(64), ''Deliverer''),
            ri.authorDeliveryRequesterUserId
        ),
        (
            ri.authorDeliveryRequesterUserId,
            CONVERT(VARCHAR(64), ''DeliveryRequester''),
            di.authorDelivererUserId
        )

    ) AS p
    (
        userId,
        roleCode,
        counterpartyUserId
    );

';

SET @phase=N'dbo.vUserActivityStatistics';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserActivityStatistics

AS

    --------------------------------------------------
    -- 1. Загальна статистика та статистика за ролями
    --------------------------------------------------

    WITH UserScopes AS
    (
        SELECT
            userId,
            CONVERT(VARCHAR(64), ''All'') AS roleCode

        FROM dbo.UserAccount

        UNION ALL

        SELECT
            userId,
            CONVERT(VARCHAR(64), ''Deliverer'')

        FROM dbo.Deliverer

        UNION ALL

        SELECT
            userId,
            CONVERT(VARCHAR(64), ''DeliveryRequester'')

        FROM dbo.DeliveryRequester
    ),


    --------------------------------------------------
    -- 2. Агрегація взаємодій
    --------------------------------------------------

    InteractionAggregation AS
    (
        SELECT

            a.userId,
            s.roleCode,

            COUNT_BIG(*) AS totalInteractionCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.interactionStatusCode =
                         ''Unilateral''
                    THEN 1
                END
            ) AS unilateralInteractionCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.interactionStatusCode =
                         ''Mutual''
                    THEN 1
                END
            ) AS mutualInteractionCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.interactionStatusCode =
                         ''Rejected''
                    THEN 1
                END
            ) AS rejectedInteractionCount,

            COUNT_BIG
            (
                DISTINCT a.counterpartyUserId
            ) AS uniqueCounterpartyCount,

            COUNT_BIG
            (
                DISTINCT
                CASE
                    WHEN a.interactionStatusCode =
                         ''Mutual''
                    THEN a.counterpartyUserId
                END
            ) AS uniqueMutualCounterpartyCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.roleCode = ''Deliverer''
                    THEN 1
                END
            ) AS delivererInteractionCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.roleCode =
                         ''DeliveryRequester''
                    THEN 1
                END
            ) AS deliveryRequesterInteractionCount

        FROM dbo.vUserInteractionActivity AS a

        CROSS APPLY
        (
            VALUES
                (a.roleCode),
                (CONVERT(VARCHAR(64), ''All''))

        ) AS s(roleCode)

        GROUP BY
            a.userId,
            s.roleCode
    ),


    --------------------------------------------------
    -- 3. Агрегація угод та результатів доставки
    --------------------------------------------------

    DealAggregation AS
    (
        SELECT

            a.userId,
            s.roleCode,

            COUNT_BIG(*) AS totalDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.isAgreed = 1
                    THEN 1
                END
            ) AS agreedDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.isActive = 1
                    THEN 1
                END
            ) AS activeDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.dealExecutionStatusCode =
                         ''Draft''
                    THEN 1
                END
            ) AS draftDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.dealExecutionStatusCode =
                         ''Fulfilled''
                    THEN 1
                END
            ) AS fulfilledDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.dealExecutionStatusCode =
                         ''Failed''
                    THEN 1
                END
            ) AS failedDealCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.isHandoverConfirmed = 1
                    THEN 1
                END
            ) AS handoverConfirmedCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.isDeliveryConfirmed = 1
                    THEN 1
                END
            ) AS deliveryConfirmedCount,

            COUNT_BIG
            (
                CASE
                    WHEN a.dealExecutionStatusCode
                         IS NULL
                    THEN 1
                END
            ) AS undefinedDealCount

        FROM dbo.vUserDealActivity AS a

        CROSS APPLY
        (
            VALUES
                (a.roleCode),
                (CONVERT(VARCHAR(64), ''All''))

        ) AS s(roleCode)

        GROUP BY
            a.userId,
            s.roleCode
    )


    --------------------------------------------------
    -- 4. Підсумкове представлення
    --------------------------------------------------

    SELECT

        u.userId,
        u.roleCode,

        -- Взаємодії

        ISNULL(i.totalInteractionCount, 0)
            AS totalInteractionCount,

        ISNULL(i.unilateralInteractionCount, 0)
            AS unilateralInteractionCount,

        ISNULL(i.mutualInteractionCount, 0)
            AS mutualInteractionCount,

        ISNULL(i.rejectedInteractionCount, 0)
            AS rejectedInteractionCount,

        ISNULL(i.uniqueCounterpartyCount, 0)
            AS uniqueCounterpartyCount,

        ISNULL(i.uniqueMutualCounterpartyCount, 0)
            AS uniqueMutualCounterpartyCount,

        -- Угоди

        ISNULL(d.totalDealCount, 0)
            AS totalDealCount,

        ISNULL(d.agreedDealCount, 0)
            AS agreedDealCount,

        ISNULL(d.activeDealCount, 0)
            AS activeDealCount,

        ISNULL(d.draftDealCount, 0)
            AS draftDealCount,

        ISNULL(d.fulfilledDealCount, 0)
            AS fulfilledDealCount,

        ISNULL(d.failedDealCount, 0)
            AS failedDealCount,

        ISNULL(d.undefinedDealCount, 0)
            AS undefinedDealCount,

        -- Фізична доставка

        ISNULL(d.handoverConfirmedCount, 0)
            AS handoverConfirmedCount,

        ISNULL(d.deliveryConfirmedCount, 0)
            AS deliveryConfirmedCount,

        -- Частка успішно завершених угод

        CONVERT
        (
            DECIMAL(5,2),

            100.0 * ISNULL(d.fulfilledDealCount, 0)

            / NULLIF
            (
                ISNULL(d.fulfilledDealCount, 0)
                +
                ISNULL(d.failedDealCount, 0),

                0
            )

        ) AS dealSuccessRatePercent,

        -- Активність за ролями

        ISNULL(i.delivererInteractionCount, 0)
            AS delivererInteractionCount,

        ISNULL(i.deliveryRequesterInteractionCount, 0)
            AS deliveryRequesterInteractionCount,

        -- Найпопулярніша роль

        CASE

            WHEN u.roleCode <> ''All''
                THEN NULL

            WHEN ISNULL(i.delivererInteractionCount, 0)
                 >
                 ISNULL(i.deliveryRequesterInteractionCount, 0)

                THEN ''Deliverer''

            WHEN ISNULL(i.deliveryRequesterInteractionCount, 0)
                 >
                 ISNULL(i.delivererInteractionCount, 0)

                THEN ''DeliveryRequester''

            ELSE NULL

        END AS mostPopularRoleCode,

        CAST
        (
            CASE

                WHEN u.roleCode = ''All''

                 AND i.delivererInteractionCount > 0

                 AND i.delivererInteractionCount =
                     i.deliveryRequesterInteractionCount

                THEN 1 ELSE 0

            END AS BIT

        ) AS isRolePopularityTied

    FROM UserScopes AS u

    LEFT JOIN InteractionAggregation AS i

        ON i.userId = u.userId
       AND i.roleCode = u.roleCode

    LEFT JOIN DealAggregation AS d

        ON d.userId = u.userId
       AND d.roleCode = u.roleCode;

';

SET @phase=N'dbo.vUserOrderHistory';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserOrderHistory

AS

    WITH Orders AS
    (
        --------------------------------------------------
        -- Замовлення курєра
        --------------------------------------------------

        SELECT

            d.authorDelivererUserId AS userId,

            CONVERT
            (
                VARCHAR(64),
                ''Deliverer''
            ) AS roleCode,

            d.delivererIntentId AS orderId,

            d.delivererIntentId,

            CONVERT(BIGINT, NULL)
                AS deliveryRequesterIntentId,

            CONVERT(BIGINT, NULL)
                AS deliveryRequesterShipmentId,

            d.createdAtUtc,
            d.orderStatusCode,

            d.totalInteractionCount,
            d.unilateralInteractionCount,
            d.mutualInteractionCount,
            d.rejectedInteractionCount,

            d.totalDealCount,
            d.activeDealCount,
            d.fulfilledDealCount,

            d.lastDealId,
            d.lastDealExecutionStatusCode,
            d.lastDealCreatedAtUtc

        FROM dbo.vDelivererIntentDetails AS d


        UNION ALL


        --------------------------------------------------
        -- Замовлення замовника
        --------------------------------------------------

        SELECT

            r.authorDeliveryRequesterUserId,

            CONVERT
            (
                VARCHAR(64),
                ''DeliveryRequester''
            ),

            r.deliveryRequesterIntentId,

            CONVERT(BIGINT, NULL),

            r.deliveryRequesterIntentId,

            r.deliveryRequesterShipmentId,

            r.createdAtUtc,
            r.orderStatusCode,

            r.totalInteractionCount,
            r.unilateralInteractionCount,
            r.mutualInteractionCount,
            r.rejectedInteractionCount,

            r.totalDealCount,
            r.activeDealCount,
            r.fulfilledDealCount,

            r.lastDealId,
            r.lastDealExecutionStatusCode,
            r.lastDealCreatedAtUtc

        FROM dbo.vDeliveryRequesterIntentDetails AS r
    )


    --------------------------------------------------
    -- Результуюча історія
    --------------------------------------------------

    SELECT

        userId,
        roleCode,

        orderId,

        delivererIntentId,
        deliveryRequesterIntentId,
        deliveryRequesterShipmentId,

        createdAtUtc,

        orderStatusCode,


        --------------------------------------------------
        -- Обчислюваний результат завершення Order
        --------------------------------------------------

        CASE

            WHEN fulfilledDealCount > 0

                THEN ''Fulfilled''

            WHEN orderStatusCode = ''Cancelled''

                THEN ''Cancelled''

        END AS orderHistoryStatusCode,


        CAST
        (
            CASE

                WHEN fulfilledDealCount > 0
                    THEN 1 ELSE 0

            END AS BIT

        ) AS isFulfilled,


        CAST
        (
            CASE

                WHEN orderStatusCode = ''Cancelled''
                    THEN 1 ELSE 0

            END AS BIT

        ) AS isCancelled,


        --------------------------------------------------
        -- Взаємодії
        --------------------------------------------------

        totalInteractionCount,
        unilateralInteractionCount,
        mutualInteractionCount,
        rejectedInteractionCount,


        --------------------------------------------------
        -- Угоди
        --------------------------------------------------

        totalDealCount,
        activeDealCount,
        fulfilledDealCount,

        lastDealId,
        lastDealExecutionStatusCode,
        lastDealCreatedAtUtc,


        --------------------------------------------------
        -- Діагностика цілісності історичного стану
        --------------------------------------------------

        CAST
        (
            CASE

                WHEN fulfilledDealCount > 1
                    THEN 1

                WHEN activeDealCount > 0
                    THEN 1

                WHEN fulfilledDealCount > 0

                 AND orderStatusCode = ''Cancelled''

                    THEN 1

                ELSE 0

            END AS BIT

        ) AS hasOrderHistoryInconsistency


    FROM Orders

    WHERE orderStatusCode = ''Cancelled''

       OR fulfilledDealCount > 0;

';

SET @phase=N'dbo.vUserPaymentMethodDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserPaymentMethodDetails

AS

    SELECT

        paymentMethodId,
        userId,

        maskedCardNumber,
        cardType,

        createdAtUtc,
        disabledAtUtc,

        CAST
        (
            CASE
                WHEN disabledAtUtc IS NULL
                    THEN 1
                ELSE 0
            END AS BIT
        ) AS isActive

    FROM dbo.UserPaymentMethod;

';

SET @phase=N'dbo.vUserReviewDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserReviewDetails

AS

    SELECT

        r.reviewId,
        r.negotiationId,
        n.interactionContextId,

        --------------------------------------------------
        -- Автор відгуку
        --------------------------------------------------

        r.authorUserId,

        CASE

            WHEN r.authorUserId =
                 di.authorDelivererUserId

                THEN ''Deliverer''

            WHEN r.authorUserId =
                 ri.authorDeliveryRequesterUserId

                THEN ''DeliveryRequester''

        END AS authorRoleCode,


        --------------------------------------------------
        -- Отримувач відгуку
        --------------------------------------------------

        r.targetUserId,

        CASE

            WHEN r.targetUserId =
                 di.authorDelivererUserId

                THEN ''Deliverer''

            WHEN r.targetUserId =
                 ri.authorDeliveryRequesterUserId

                THEN ''DeliveryRequester''

        END AS targetRoleCode,


        --------------------------------------------------
        -- Зміст відгуку
        --------------------------------------------------

        r.rating,
        r.comment,
        r.createdAtUtc


    FROM dbo.ReviewToUser AS r

    JOIN dbo.DealNegotiation AS n

        ON n.negotiationId =
           r.negotiationId

    JOIN dbo.InteractionContext AS i

        ON i.interactionContextId =
           n.interactionContextId

    JOIN dbo.DelivererIntent AS di

        ON di.delivererIntentId =
           i.delivererIntentId

    JOIN dbo.DeliveryRequesterIntent AS ri

        ON ri.deliveryRequesterIntentId =
           i.deliveryRequesterIntentId


    --------------------------------------------------
    -- Відгук повинен належати двом сторонам угоди
    --------------------------------------------------

    WHERE
    (
        (
            r.authorUserId =
                di.authorDelivererUserId

            AND r.targetUserId =
                ri.authorDeliveryRequesterUserId
        )

        OR

        (
            r.authorUserId =
                ri.authorDeliveryRequesterUserId

            AND r.targetUserId =
                di.authorDelivererUserId
        )
    );

';

SET @phase=N'dbo.vUserRoleRating';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserRoleRating

AS

    --------------------------------------------------
    -- Наявні ролі користувачів
    --------------------------------------------------

    WITH UserRoles AS
    (
        SELECT

            userId,

            CONVERT
            (
                VARCHAR(64),
                ''Deliverer''
            ) AS roleCode

        FROM dbo.Deliverer


        UNION ALL


        SELECT

            userId,

            CONVERT
            (
                VARCHAR(64),
                ''DeliveryRequester''
            ) AS roleCode

        FROM dbo.DeliveryRequester
    ),


    --------------------------------------------------
    -- Агреговані відгуки
    --------------------------------------------------

    ReviewAggregation AS
    (
        SELECT

            targetUserId AS userId,

            targetRoleCode AS roleCode,

            COUNT_BIG(*) AS reviewCount,

            AVG
            (
                CONVERT(DECIMAL(10,4), rating)
            ) AS averageRating,

            MAX(createdAtUtc)
                AS lastReviewAtUtc


        FROM dbo.vUserReviewDetails


        GROUP BY

            targetUserId,
            targetRoleCode
    )


    --------------------------------------------------
    -- Результуючий рейтинг
    --------------------------------------------------

    SELECT

        ur.userId,
        ur.roleCode,

        CONVERT
        (
            DECIMAL(4,2),
            ra.averageRating
        ) AS averageRating,

        ISNULL
        (
            ra.reviewCount,
            CONVERT(BIGINT, 0)
        ) AS reviewCount,

        ra.lastReviewAtUtc,

        CAST
        (
            CASE

                WHEN ra.reviewCount > 0
                THEN 1 ELSE 0

            END AS BIT
        ) AS hasRating


    FROM UserRoles AS ur

    LEFT JOIN ReviewAggregation AS ra

        ON ra.userId = ur.userId

       AND ra.roleCode = ur.roleCode;

';

SET @phase=N'dbo.vUserVerificationStatus';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserVerificationStatus

AS

    SELECT

        u.userId,

        --------------------------------------------------
        -- Остання перевірка особи
        --------------------------------------------------

        v.verificationId,
        v.documentId,

        v.verificationCode AS lastVerificationCode,

        v.checkedAtUtc AS lastVerificationAtUtc,

        v.validUntilUtc,


        --------------------------------------------------
        -- Актуальний факт верифікації
        --------------------------------------------------

        CAST
        (
            CASE

                WHEN v.verificationCode = ''Succeeded''

                 AND v.validUntilUtc >
                     SYSUTCDATETIME()

                THEN 1

                ELSE 0

            END AS BIT

        ) AS isVerified,


        --------------------------------------------------
        -- Обчислюваний статус верифікації
        --------------------------------------------------

        CASE

            WHEN v.verificationId IS NULL
                THEN ''NotVerified''

            WHEN v.verificationCode = ''Succeeded''

             AND v.validUntilUtc <= SYSUTCDATETIME()

                THEN ''Expired''

            ELSE v.verificationCode

        END AS verificationStatusCode


    FROM dbo.UserAccount AS u


    OUTER APPLY
    (
        SELECT TOP (1)

            iv.verificationId,
            iv.documentId,
            iv.verificationCode,
            iv.checkedAtUtc,
            iv.validUntilUtc

        FROM dbo.ValidatedDocument AS vd

        JOIN dbo.IdentityVerification AS iv

            ON iv.documentId = vd.documentId

        WHERE vd.userId = u.userId

        ORDER BY

            iv.checkedAtUtc DESC,
            iv.verificationId DESC

    ) AS v;

';

SET @phase=N'dbo.vUserPublicProfile';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vUserPublicProfile

AS

    WITH UserRoles AS
    (
        SELECT

            userId,

            CONVERT
            (
                VARCHAR(64),
                ''Deliverer''
            ) AS roleCode,

            registeredAtUtc AS roleRegisteredAtUtc,

            isBlocked AS isRoleBlocked

        FROM dbo.Deliverer


        UNION ALL


        SELECT

            userId,

            CONVERT
            (
                VARCHAR(64),
                ''DeliveryRequester''
            ) AS roleCode,

            registeredAtUtc AS roleRegisteredAtUtc,

            isBlocked AS isRoleBlocked

        FROM dbo.DeliveryRequester
    )


    SELECT

        --------------------------------------------------
        -- Ідентифікація профілю
        --------------------------------------------------

        u.userId,
        ur.roleCode,


        --------------------------------------------------
        -- Публічні дані верифікованої особи
        --------------------------------------------------

        CASE

            WHEN v.isVerified = 1

            THEN idc.givenName

        END AS givenName,


        CASE

            WHEN v.isVerified = 1

            THEN idc.familyName

        END AS familyName,


        v.isVerified,


        --------------------------------------------------
        -- Реєстрація
        --------------------------------------------------

        u.registeredAtUtc,

        ur.roleRegisteredAtUtc,


        --------------------------------------------------
        -- Репутація
        --------------------------------------------------

        rating.averageRating,

        ISNULL
        (
            rating.reviewCount,
            CONVERT(BIGINT, 0)
        ) AS reviewCount,

        ISNULL
        (
            rating.hasRating,
            CONVERT(BIT, 0)
        ) AS hasRating,


        --------------------------------------------------
        -- Доступність користувача та ролі
        --------------------------------------------------

        u.isBlocked AS isAccountBlocked,

        ur.isRoleBlocked,


        CAST
        (
            CASE

                WHEN u.isBlocked = 0

                 AND ur.isRoleBlocked = 0

                 AND v.isVerified = 1

                THEN 1

                ELSE 0

            END AS BIT

        ) AS isAvailable


    FROM UserRoles AS ur

    JOIN dbo.UserAccount AS u

        ON u.userId = ur.userId

    JOIN dbo.vUserVerificationStatus AS v

        ON v.userId = u.userId

    LEFT JOIN dbo.IDCardData AS idc

        ON idc.documentId = v.documentId

    LEFT JOIN dbo.vUserRoleRating AS rating

        ON rating.userId = ur.userId

       AND rating.roleCode = ur.roleCode;

';

SET @phase=N'dbo.vDelivererPublicOrderDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vDelivererPublicOrderDetails

AS

    SELECT

        -- Order identification

        d.delivererIntentId,
        d.authorDelivererUserId,

        d.createdAtUtc,
        d.orderStatusCode,


        -- Author profile

        p.roleCode AS authorRoleCode,

        p.givenName,
        p.familyName,

        p.isVerified,

        p.registeredAtUtc AS authorRegisteredAtUtc,

        p.averageRating,
        p.reviewCount,
        p.hasRating,


        -- Author statistics

        s.fulfilledDealCount AS authorFulfilledDealCount,


        -- Route parameters

        d.startingCoordinates,
        d.endCoordinates,

        d.departureTimeAtUtc,


        -- Shipment restrictions

        d.availableMaxWeight,
        d.availableMaxLength,
        d.availableMaxDepth,
        d.availableMaxHeight,


        -- Financial parameters

        d.minRewardReceived,
        d.maxRewardReceived,


        -- Availability

        d.isAvailableAsTarget


    FROM dbo.vDelivererIntentDetails AS d

    JOIN dbo.vUserPublicProfile AS p

        ON p.userId = d.authorDelivererUserId

       AND p.roleCode = ''Deliverer''


    LEFT JOIN dbo.vUserActivityStatistics AS s

        ON s.userId = p.userId

       AND s.roleCode = p.roleCode


    WHERE d.isAvailableAsTarget = 1

      AND p.isAvailable = 1;

';

SET @phase=N'dbo.vDeliveryRequesterPublicOrderDetails';
EXEC sys.sp_executesql N'
CREATE   VIEW dbo.vDeliveryRequesterPublicOrderDetails

AS

    SELECT

        -- Order identification

        r.deliveryRequesterIntentId,
        r.authorDeliveryRequesterUserId,

        r.createdAtUtc,
        r.orderStatusCode,


        -- Author profile

        p.roleCode AS authorRoleCode,

        p.givenName,
        p.familyName,

        p.isVerified,

        p.registeredAtUtc AS authorRegisteredAtUtc,

        p.averageRating,
        p.reviewCount,
        p.hasRating,


        -- Author statistics

        s.fulfilledDealCount AS authorFulfilledDealCount,


        -- Delivery parameters

        r.receivingCoordinates,
        r.destinationCoordinates,


        -- Shipment details

        r.deliveryRequesterShipmentId,

        r.shipmentName,
        r.shipmentDescription,

        r.shipmentWeight,
        r.shipmentLength,
        r.shipmentDepth,
        r.shipmentHeight,


        -- Financial parameters

        r.minPriceWithoutCommission,
        r.maxPriceWithoutCommission,


        -- Availability

        r.isAvailableAsTarget


    FROM dbo.vDeliveryRequesterIntentDetails AS r

    JOIN dbo.vUserPublicProfile AS p

        ON p.userId = r.authorDeliveryRequesterUserId

       AND p.roleCode = ''DeliveryRequester''


    LEFT JOIN dbo.vUserActivityStatistics AS s

        ON s.userId = p.userId

       AND s.roleCode = p.roleCode


    WHERE r.isAvailableAsTarget = 1

      AND p.isAvailable = 1;

';

SET @phase=N'dbo.AcceptInteractionContext';
EXEC sys.sp_executesql N'
-- Процедура прийняття взаємодії
ALTER   PROCEDURE dbo.AcceptInteractionContext
    @InteractionContextId BIGINT,
    @ResponderUserId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    /*
        Призначення:
            Підтвердження односторонньої взаємодії
            другою стороною.

        Перехід:
            Unilateral -> Mutual

        Обмеження:
            - Взаємодія повинна існувати.
            - Поточний стан: Unilateral.
            - ResponderUserId повинен бути автором
              цільового Order.
            - Повторне підтвердження заборонено.

        Примітка:
            ResponderUserId повинен надходити
            із перевіреного контексту автентифікації.
    */

    IF @InteractionContextId IS NULL
       OR @ResponderUserId IS NULL
    BEGIN
        THROW 51040,
            N''InteractionContextId and ResponderUserId are required.'',
            1;
    END;

    UPDATE ic
    SET interactionStatusCode = ''Mutual''
    FROM dbo.InteractionContext AS ic
    WHERE ic.interactionContextId = @InteractionContextId
      AND ic.interactionStatusCode = ''Unilateral''
      AND
      (
          (
              ic.requestInitiatorCode = ''Deliverer''
              AND EXISTS
              (
                  SELECT 1
                  FROM dbo.DeliveryRequesterIntent AS r
                  WHERE r.deliveryRequesterIntentId =
                        ic.deliveryRequesterIntentId
                    AND r.authorDeliveryRequesterUserId =
                        @ResponderUserId
              )
          )
          OR
          (
              ic.requestInitiatorCode = ''DeliveryRequester''
              AND EXISTS
              (
                  SELECT 1
                  FROM dbo.DelivererIntent AS d
                  WHERE d.delivererIntentId =
                        ic.delivererIntentId
                    AND d.authorDelivererUserId =
                        @ResponderUserId
              )
          )
      );

    IF @@ROWCOUNT <> 1
    BEGIN
        THROW 51041,
            N''Interaction cannot be accepted: invalid state or responder.'',
            1;
    END;

    SELECT
        interactionContextId,
        interactionStatusCode
    FROM dbo.InteractionContext
    WHERE interactionContextId = @InteractionContextId;
END;';

SET @phase=N'dbo.AcquireInteractionIntentLocks';
EXEC sys.sp_executesql N'
-- Допоміжна для конкурентних змін
ALTER   PROCEDURE dbo.AcquireInteractionIntentLocks
    @InteractionContextId BIGINT,
    @DelivererIntentId BIGINT OUTPUT,
    @DeliveryRequesterIntentId BIGINT OUTPUT,
    @RequestInitiatorCode VARCHAR(64) OUTPUT,
    @InteractionStatusCode VARCHAR(64) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    IF @@TRANCOUNT = 0
        THROW 51100, N''Active transaction required.'', 1;

    /*
        Спочатку отримуємо ідентифікатори.
        Поки не утримуємо блокування контексту.
    */

    SELECT
        @DelivererIntentId = delivererIntentId,
        @DeliveryRequesterIntentId = deliveryRequesterIntentId
    FROM dbo.InteractionContext
    WHERE interactionContextId = @InteractionContextId;

    IF @DelivererIntentId IS NULL
       OR @DeliveryRequesterIntentId IS NULL
        THROW 51101, N''InteractionContext not found.'', 1;

    DECLARE @DResource NVARCHAR(255) = CONCAT(
        N''PassBy:Intent:D:'',
        CONVERT(NVARCHAR(20), @DelivererIntentId)
    );

    DECLARE @RResource NVARCHAR(255) = CONCAT(
        N''PassBy:Intent:R:'',
        CONVERT(NVARCHAR(20), @DeliveryRequesterIntentId)
    );

    DECLARE @FirstResource NVARCHAR(255);
    DECLARE @SecondResource NVARCHAR(255);
    DECLARE @LockResult INT;

    IF @DResource COLLATE Latin1_General_100_BIN2
       < @RResource COLLATE Latin1_General_100_BIN2
    BEGIN
        SET @FirstResource = @DResource;
        SET @SecondResource = @RResource;
    END
    ELSE
    BEGIN
        SET @FirstResource = @RResource;
        SET @SecondResource = @DResource;
    END;

    EXEC @LockResult = sys.sp_getapplock
        @Resource = @FirstResource,
        @LockMode = ''Exclusive'',
        @LockOwner = ''Transaction'',
        @DbPrincipal = ''public'',
        @LockTimeout = 10000;

    IF @LockResult < 0
        THROW 51102, N''First intent lock failed.'', 1;

    EXEC @LockResult = sys.sp_getapplock
        @Resource = @SecondResource,
        @LockMode = ''Exclusive'',
        @LockOwner = ''Transaction'',
        @DbPrincipal = ''public'',
        @LockTimeout = 10000;

    IF @LockResult < 0
        THROW 51103, N''Second intent lock failed.'', 1;

    /*
        Тепер фіксуємо контекст і перевіряємо,
        що його зв''язки не змінилися.
    */

    SELECT
        @RequestInitiatorCode = requestInitiatorCode,
        @InteractionStatusCode = interactionStatusCode
    FROM dbo.InteractionContext WITH (UPDLOCK, HOLDLOCK)
    WHERE interactionContextId = @InteractionContextId
      AND delivererIntentId = @DelivererIntentId
      AND deliveryRequesterIntentId =
          @DeliveryRequesterIntentId;

    IF @@ROWCOUNT <> 1
        THROW 51104, N''InteractionContext changed.'', 1;
END;';

SET @phase=N'dbo.AcceptCollaborativeDeal';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.AcceptCollaborativeDeal

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @ExpectedRevisionId BIGINT,

    @PickupConfirmationTokenEncrypted VARBINARY(MAX),
    @DeliveryConfirmationTokenEncrypted VARBINARY(MAX)

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Валідація параметрів
    --------------------------------------------------

    IF @NegotiationId IS NULL
       OR @ActorUserId IS NULL
       OR @ExpectedRevisionId IS NULL
       OR @ExpectedRevisionId <= 0

        THROW 51442,
            N''Invalid agreement parameters.'',
            1;


    IF ISNULL(DATALENGTH(@PickupConfirmationTokenEncrypted), 0) = 0
       OR ISNULL(DATALENGTH(@DeliveryConfirmationTokenEncrypted), 0) = 0

        THROW 51443,
            N''Both encrypted confirmation tokens are required.'',
            1;


    IF @PickupConfirmationTokenEncrypted =
       @DeliveryConfirmationTokenEncrypted

        THROW 51444,
            N''Encrypted confirmation tokens must be different.'',
            1;


    --------------------------------------------------
    -- 2. Локальні змінні
    --------------------------------------------------

    DECLARE @InteractionContextId BIGINT;

    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DelivererUserId BIGINT;
    DECLARE @RequesterUserId BIGINT;

    DECLARE @DStatus VARCHAR(64);
    DECLARE @RStatus VARCHAR(64);

    DECLARE @LastProposedByUserId BIGINT;
    DECLARE @CurrentRevisionId BIGINT;

    DECLARE @ReceivingCoordinates GEOGRAPHY;
    DECLARE @DestinationCoordinates GEOGRAPHY;

    DECLARE @FinalPriceWithoutCommission DECIMAL(18,2);

    DECLARE @SenderParticipantId BIGINT;
    DECLARE @ReceiverParticipantId BIGINT;

    DECLARE @StartDeliverySecretId BIGINT;
    DECLARE @FinishDeliverySecretId BIGINT;

    DECLARE @AgreedAtUtc DATETIME2(7);
    DECLARE @OrderReference NVARCHAR(100);


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 3. Визначення контексту взаємодії
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;


        IF @InteractionContextId IS NULL

            THROW 51445,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 4. Конкурентне блокування Order та взаємодії
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 51446,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 5. Визначення сторін взаємодії
        --------------------------------------------------

        SELECT
            @DelivererUserId = authorDelivererUserId,
            @DStatus = orderStatusCode

        FROM dbo.DelivererIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE delivererIntentId = @DId;


        SELECT
            @RequesterUserId = authorDeliveryRequesterUserId,
            @RStatus = orderStatusCode

        FROM dbo.DeliveryRequesterIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE deliveryRequesterIntentId = @RId;


        IF @DelivererUserId IS NULL
           OR @RequesterUserId IS NULL
           OR @DelivererUserId = @RequesterUserId

            THROW 51447,
                N''Invalid interaction parties.'',
                1;


        IF @ActorUserId NOT IN
        (
            @DelivererUserId,
            @RequesterUserId
        )

            THROW 51448,
                N''Actor does not participate in the interaction.'',
                1;


        IF @DStatus NOT IN (''Private'', ''Published'')
           OR @RStatus NOT IN (''Private'', ''Published'')

            THROW 52203,
                N''Intents are not eligible for agreement.'',
                1;


        --------------------------------------------------
        -- 6. Перевірка доступності акаунтів сторін
        --------------------------------------------------

        IF
        (
            SELECT COUNT_BIG(*)

            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId IN
            (
                @DelivererUserId,
                @RequesterUserId
            )

            AND isBlocked = 0

        ) <> 2

            THROW 52204,
                N''Both negotiating parties must be active.'',
                1;


        --------------------------------------------------
        -- 7. Блокування переговорів
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DealNegotiation
                WITH (UPDLOCK, HOLDLOCK)

            WHERE negotiationId = @NegotiationId

              AND interactionContextId =
                  @InteractionContextId

              AND cancelledAtUtc IS NULL
        )

            THROW 51449,
                N''Negotiation is unavailable.'',
                1;


        --------------------------------------------------
        -- 8. Перевірка поточного стану угоди
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND dealExecutionStatusCode = ''Draft''

              AND isActive = 1
              AND isLatestDeal = 1
              AND isAgreed = 0

              AND hasDealInconsistency = 0
              AND isExecutionBlocked = 0
        )

            THROW 51450,
                N''Only the latest active draft can be accepted.'',
                1;


        --------------------------------------------------
        -- 9. Перевірка конфліктних угод
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails AS d

            WHERE d.negotiationId <> @NegotiationId

              AND
              (
                  d.delivererIntentId = @DId
                  OR
                  d.deliveryRequesterIntentId = @RId
              )

              AND
              (
                  d.isActive = 1

                  OR d.dealExecutionStatusCode =
                     ''Fulfilled''
              )
        )

            THROW 51454,
                N''At least one intent has a conflicting deal.'',
                1;


        --------------------------------------------------
        -- 10. Реконструкція останньої редакції
        --------------------------------------------------

        SELECT
            @CurrentRevisionId = revisionId,

            @LastProposedByUserId = authorUserId,

            @ReceivingCoordinates =
                receivingCoordinates,

            @DestinationCoordinates =
                destinationCoordinates,

            @FinalPriceWithoutCommission =
                finalPriceWithoutCommission,

            @SenderParticipantId =
                senderParticipantId,

            @ReceiverParticipantId =
                receiverParticipantId

        FROM dbo.vDealRevisionDetails

        WHERE negotiationId = @NegotiationId
          AND isLatestRevision = 1;


        --------------------------------------------------
        -- 11. Перевірка актуальності редакції
        --------------------------------------------------

        IF @CurrentRevisionId IS NULL
           OR @CurrentRevisionId <> @ExpectedRevisionId

            THROW 51453,
                N''Expected revision is outdated.'',
                1;


        --------------------------------------------------
        -- 12. Перевірка сторони погодження
        --------------------------------------------------

        IF @LastProposedByUserId IS NULL

           OR @LastProposedByUserId NOT IN
           (
               @DelivererUserId,
               @RequesterUserId
           )

            THROW 51451,
                N''Invalid proposal author.'',
                1;


        IF @ActorUserId = @LastProposedByUserId

            THROW 51452,
                N''A user cannot accept their own proposal.'',
                1;


        --------------------------------------------------
        -- 13. Перевірка повноти умов
        --------------------------------------------------

        IF @ReceivingCoordinates IS NULL
           OR @DestinationCoordinates IS NULL
           OR @FinalPriceWithoutCommission IS NULL
           OR @SenderParticipantId IS NULL
           OR @ReceiverParticipantId IS NULL

            THROW 52205,
                N''Deal terms are incomplete.'',
                1;


        IF @FinalPriceWithoutCommission <= 0

            THROW 52206,
                N''Invalid final deal price.'',
                1;


        IF @SenderParticipantId = @ReceiverParticipantId

            THROW 52207,
                N''Sender and receiver must be different participants.'',
                1;


        --------------------------------------------------
        -- 14. Перевірка координат
        --------------------------------------------------

        IF @ReceivingCoordinates.STSrid <> 4326

           OR @ReceivingCoordinates.STGeometryType() <> N''Point''

           OR @ReceivingCoordinates.STIsEmpty() = 1

           OR @DestinationCoordinates.STSrid <> 4326

           OR @DestinationCoordinates.STGeometryType() <> N''Point''

           OR @DestinationCoordinates.STIsEmpty() = 1

            THROW 52208,
                N''Invalid agreed coordinates.'',
                1;


        --------------------------------------------------
        -- 15. Перевірка активності учасників доставки
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vDealParticipantDetails

            WHERE negotiationId = @NegotiationId

              AND participantId = @SenderParticipantId

              AND participantRoleCode = ''Sender''

              AND participantStatusCode = ''Active''
        )

            THROW 52209,
                N''Sender must be an active delivery participant.'',
                1;


        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vDealParticipantDetails

            WHERE negotiationId = @NegotiationId

              AND participantId = @ReceiverParticipantId

              AND participantRoleCode = ''Receiver''

              AND participantStatusCode = ''Active''
        )

            THROW 52210,
                N''Receiver must be an active delivery participant.'',
                1;


        --------------------------------------------------
        -- 16. Створення секрету передачі посилки
        --------------------------------------------------

        INSERT INTO dbo.DeliverySecret
        (
            confirmationTokenEncrypted
        )
        VALUES
        (
            @PickupConfirmationTokenEncrypted
        );


        SET @StartDeliverySecretId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        --------------------------------------------------
        -- 17. Створення секрету вручення посилки
        --------------------------------------------------

        INSERT INTO dbo.DeliverySecret
        (
            confirmationTokenEncrypted
        )
        VALUES
        (
            @DeliveryConfirmationTokenEncrypted
        );


        SET @FinishDeliverySecretId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        --------------------------------------------------
        -- 18. Формування незмінних атрибутів угоди
        --------------------------------------------------

        SET @AgreedAtUtc = SYSUTCDATETIME();

        SET @OrderReference =
            CONVERT(NVARCHAR(36), NEWID());


        --------------------------------------------------
        -- 19. Фізичне укладання угоди
        --------------------------------------------------

        INSERT INTO dbo.CollaborativeDeal
        (
            negotiationId,

            destinationCoordinates,
            receivingCoordinates,

            finalPriceWithoutCommission,
            currency,
            orderReference,

            agreedAtUtc,

            senderParticipantId,
            receiverParticipantId,

            startDeliverySecretId,
            finishDeliverySecretId
        )
        VALUES
        (
            @NegotiationId,

            @DestinationCoordinates,
            @ReceivingCoordinates,

            @FinalPriceWithoutCommission,
            ''UAH'',
            @OrderReference,

            @AgreedAtUtc,

            @SenderParticipantId,
            @ReceiverParticipantId,

            @StartDeliverySecretId,
            @FinishDeliverySecretId
        );


        --------------------------------------------------
        -- 20. Перевірка сформованого стану угоди
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND latestRevisionId = @ExpectedRevisionId

              AND isAgreed = 1

              AND delivererAccepted = 1
              AND deliveryRequesterAccepted = 1

              AND areDeliveryParticipantsActive = 1

              AND isActive = 1
              AND isLatestDeal = 1

              AND hasDealInconsistency = 0
              AND hasPaymentInconsistency = 0
              AND isExecutionBlocked = 0

              AND dealExecutionStatusCode =
                  ''AwaitingPaymentMethodSelection''

              AND finalPriceWithCommission IS NOT NULL
        )

            THROW 52211,
                N''The agreed deal is inconsistent.'',
                1;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 21. Повернення стану укладеної угоди
        --------------------------------------------------

        SELECT *
        FROM dbo.vCollaborativeDealDetails
        WHERE negotiationId = @NegotiationId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.AcquireTrustedConnectionPairLock';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.AcquireTrustedConnectionPairLock

    @FirstUserId BIGINT,
    @SecondUserId BIGINT

AS
BEGIN

    SET NOCOUNT ON;

    IF @@TRANCOUNT = 0

        THROW 52803,
            N''An active transaction is required.'',
            1;


    IF @FirstUserId IS NULL
       OR @SecondUserId IS NULL
       OR @FirstUserId = @SecondUserId

        THROW 52804,
            N''Invalid user pair.'',
            1;


    DECLARE @LowerUserId BIGINT;
    DECLARE @HigherUserId BIGINT;

    DECLARE @Resource NVARCHAR(255);
    DECLARE @LockResult INT;


    SELECT
        @LowerUserId =
            CASE
                WHEN @FirstUserId < @SecondUserId
                THEN @FirstUserId
                ELSE @SecondUserId
            END,

        @HigherUserId =
            CASE
                WHEN @FirstUserId > @SecondUserId
                THEN @FirstUserId
                ELSE @SecondUserId
            END;


    SET @Resource = CONCAT
    (
        N''PassBy:TrustedConnection:'',
        @LowerUserId,
        N'':'',
        @HigherUserId
    );


    EXEC @LockResult = sys.sp_getapplock

        @Resource = @Resource,
        @LockMode = ''Exclusive'',
        @LockOwner = ''Transaction'',
        @DbPrincipal = ''public'',
        @LockTimeout = 10000;


    IF @LockResult < 0

        THROW 52805,
            N''Failed to lock trusted connection pair.'',
            1;

END;';

SET @phase=N'dbo.AssertTrustedConnectionUsersEligible';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.AssertTrustedConnectionUsersEligible

    @FirstUserId BIGINT,
    @SecondUserId BIGINT

AS
BEGIN

    SET NOCOUNT ON;

    DECLARE @NowUtc DATETIME2(7) = SYSUTCDATETIME();


    IF
    (
        SELECT COUNT_BIG(*)

        FROM dbo.UserAccount AS u WITH (HOLDLOCK)

        OUTER APPLY
        (
            SELECT TOP (1)
                iv.verificationCode,
                iv.validUntilUtc

            FROM dbo.ValidatedDocument AS vd

            JOIN dbo.IdentityVerification AS iv
                ON iv.documentId = vd.documentId

            WHERE vd.userId = u.userId

            ORDER BY
                iv.checkedAtUtc DESC,
                iv.verificationId DESC

        ) AS verification

        WHERE u.userId IN
        (
            @FirstUserId,
            @SecondUserId
        )

          AND u.isBlocked = 0

          AND verification.verificationCode =
              ''Succeeded''

          AND verification.validUntilUtc > @NowUtc

    ) <> 2

        THROW 52806,
            N''Both users must have active verified accounts.'',
            1;

END;';

SET @phase=N'dbo.CloseInteractionContext';
EXEC sys.sp_executesql N'

    ALTER PROCEDURE dbo.CloseInteractionContext
        @InteractionContextId BIGINT,
        @ActorUserId BIGINT
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;

        --------------------------------------------------
        -- 1. Валідація параметрів
        --------------------------------------------------

        IF @InteractionContextId IS NULL
           OR @ActorUserId IS NULL
            THROW 51634,
                N''Invalid interaction closure parameters.'',
                1;

        DECLARE @DId BIGINT;
        DECLARE @RId BIGINT;

        DECLARE @InitiatorCode VARCHAR(64);
        DECLARE @CurrentStatus VARCHAR(64);

        DECLARE @DelivererUserId BIGINT;
        DECLARE @RequesterUserId BIGINT;

        DECLARE @WasChanged BIT = 0;

        BEGIN TRY
            BEGIN TRANSACTION;

            --------------------------------------------------
            -- 2. Блокування Order та InteractionContext
            --------------------------------------------------

            EXEC dbo.AcquireInteractionIntentLocks
                @InteractionContextId =
                    @InteractionContextId,

                @DelivererIntentId =
                    @DId OUTPUT,

                @DeliveryRequesterIntentId =
                    @RId OUTPUT,

                @RequestInitiatorCode =
                    @InitiatorCode OUTPUT,

                @InteractionStatusCode =
                    @CurrentStatus OUTPUT;

            --------------------------------------------------
            -- 3. Визначення учасників
            --------------------------------------------------

            SELECT
                @DelivererUserId =
                    authorDelivererUserId
            FROM dbo.DelivererIntent
            WHERE delivererIntentId = @DId;

            SELECT
                @RequesterUserId =
                    authorDeliveryRequesterUserId
            FROM dbo.DeliveryRequesterIntent
            WHERE deliveryRequesterIntentId = @RId;

            IF @DelivererUserId IS NULL
               OR @RequesterUserId IS NULL
                THROW 51635,
                    N''Linked Orders not found.'',
                    1;

            IF @ActorUserId NOT IN
            (
                @DelivererUserId,
                @RequesterUserId
            )
                THROW 51636,
                    N''Actor does not participate in this interaction.'',
                    1;

            --------------------------------------------------
            -- 4. Повторне завершення
            --------------------------------------------------

            IF @CurrentStatus = ''Rejected''
            BEGIN
                COMMIT TRANSACTION;

                SELECT
                    @InteractionContextId
                        AS interactionContextId,
                    @CurrentStatus
                        AS previousInteractionStatusCode,
                    @CurrentStatus
                        AS interactionStatusCode,
                    @WasChanged
                        AS wasChanged;

                RETURN;
            END;

            --------------------------------------------------
            -- 5. Перевірка поточного стану
            --------------------------------------------------

            IF @CurrentStatus NOT IN
            (
                ''Unilateral'',
                ''Mutual''
            )
                THROW 51637,
                    N''Invalid interaction state.'',
                    1;

            --------------------------------------------------
            -- 6. Перевірка пов''язаних угод
            --
            -- Failed не перешкоджає завершенню.
            -- Будь-яка інша угода перешкоджає.
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1
                FROM dbo.vCollaborativeDealDetails AS cd
                    WITH (UPDLOCK, HOLDLOCK)
                WHERE cd.interactionContextId =
                      @InteractionContextId
                  AND (
                      cd.isActive = 1
                      OR cd.dealExecutionStatusCode = ''Fulfilled''
                  )
            )
                THROW 51638,
                    N''Interaction has an active or fulfilled deal.'',
                    1;

            --------------------------------------------------
            -- 7. Завершення взаємодії
            --------------------------------------------------

            UPDATE dbo.InteractionContext
            SET interactionStatusCode = ''Rejected''
            WHERE interactionContextId =
                  @InteractionContextId
              AND interactionStatusCode =
                  @CurrentStatus;

            IF @@ROWCOUNT <> 1
                THROW 51639,
                    N''Interaction closure failed.'',
                    1;

            SET @WasChanged = 1;

            COMMIT TRANSACTION;

            SELECT
                @InteractionContextId
                    AS interactionContextId,
                @CurrentStatus
                    AS previousInteractionStatusCode,
                ''Rejected''
                    AS interactionStatusCode,
                @WasChanged
                    AS wasChanged;

        END TRY
        BEGIN CATCH

            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            THROW;

        END CATCH;
    END;';

SET @phase=N'dbo.CompleteCollaborativeDeal';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.CompleteCollaborativeDeal

    @CollaborativeDealId BIGINT

AS
BEGIN

    SET NOCOUNT ON;

    IF @CollaborativeDealId IS NULL

        THROW 52515,
            N''Deal identifier is required.'',
            1;


    SELECT
        negotiationId,
        negotiationId AS collaborativeDealId,

        dealExecutionStatusCode,

        isHandoverConfirmed,
        isDeliveryConfirmed,

        isAuthorizationSucceeded,
        isSettlementSucceeded,
        isCourierPayoutSucceeded,

        isActive,
        isFinalized

    FROM dbo.vCollaborativeDealDetails

    WHERE negotiationId = @CollaborativeDealId

      AND dealExecutionStatusCode = ''Fulfilled''

      AND isFinalized = 1
      AND isActive = 0

      AND hasDealInconsistency = 0
      AND hasPaymentInconsistency = 0
      AND isPaymentOutcomeUncertain = 0
      AND isExecutionBlocked = 0;


    IF @@ROWCOUNT <> 1

        THROW 52516,
            N''Deal has not been successfully fulfilled.'',
            1;

END;';

SET @phase=N'dbo.ConfirmDealDeliveryStage';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.ConfirmDealDeliveryStage

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @StageCode VARCHAR(16),
    @VerifiedTokenEncrypted VARBINARY(MAX)

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Валідація параметрів
    --------------------------------------------------

    IF @NegotiationId IS NULL
       OR @ActorUserId IS NULL
       OR @StageCode IS NULL
       OR @StageCode NOT IN (''Handover'', ''Delivery'')
       OR ISNULL(DATALENGTH(@VerifiedTokenEncrypted), 0) = 0

        THROW 52305,
            N''Invalid confirmation parameters.'',
            1;


    --------------------------------------------------
    -- 2. Локальні змінні
    --------------------------------------------------

    DECLARE @InteractionContextId BIGINT;

    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DeliverySecretId BIGINT;

    DECLARE @ExpectedStatus VARCHAR(64);
    DECLARE @ResultStatus VARCHAR(64);

    DECLARE @ConfirmedAtUtc DATETIME2(7);


    SET @ExpectedStatus =
        CASE @StageCode
            WHEN ''Handover'' THEN ''AwaitingHandover''
            WHEN ''Delivery'' THEN ''InTransit''
        END;

    SET @ResultStatus =
        CASE @StageCode
            WHEN ''Handover'' THEN ''InTransit''
            WHEN ''Delivery'' THEN ''AwaitingPayout''
        END;


    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 3. Визначення контексту взаємодії
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;


        IF @InteractionContextId IS NULL
            THROW 52306,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 4. Конкурентне блокування Order та взаємодії
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52307,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 5. Перевірка особи кур''єра
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DelivererIntent AS d
                WITH (UPDLOCK, HOLDLOCK)

            JOIN dbo.UserAccount AS u
                WITH (HOLDLOCK)

                ON u.userId = d.authorDelivererUserId

            WHERE d.delivererIntentId = @DId
              AND d.authorDelivererUserId = @ActorUserId
              AND u.isBlocked = 0
        )

            THROW 52308,
                N''Only the active courier may confirm delivery.'',
                1;


        --------------------------------------------------
        -- 6. Перевірка фізично укладеної угоди
        --------------------------------------------------

        SELECT
            @DeliverySecretId =
                CASE @StageCode

                    WHEN ''Handover''
                        THEN startDeliverySecretId

                    WHEN ''Delivery''
                        THEN finishDeliverySecretId

                END

        FROM dbo.CollaborativeDeal
            WITH (UPDLOCK, HOLDLOCK)

        WHERE negotiationId = @NegotiationId;


        IF @DeliverySecretId IS NULL
            THROW 52309,
                N''Agreed deal not found.'',
                1;


        --------------------------------------------------
        -- 7. Перевірка життєвого циклу угоди
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND isAgreed = 1
              AND isActive = 1
              AND isLatestDeal = 1

              AND dealExecutionStatusCode =
                  @ExpectedStatus

              AND isAuthorizationSucceeded = 1

              AND isExecutionBlocked = 0
              AND hasDealInconsistency = 0
              AND hasPaymentInconsistency = 0
        )

            THROW 52310,
                N''Invalid deal state for delivery confirmation.'',
                1;


        --------------------------------------------------
        -- 8. Перевірка послідовності фізичної доставки
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vDealDeliveryState

            WHERE negotiationId = @NegotiationId

              AND
              (
                  (
                      @StageCode = ''Handover''

                      AND isHandoverConfirmed = 0
                      AND isDeliveryConfirmed = 0
                  )
                  OR
                  (
                      @StageCode = ''Delivery''

                      AND isHandoverConfirmed = 1
                      AND isDeliveryConfirmed = 0
                  )
              )
        )

            THROW 52311,
                N''Invalid physical delivery sequence.'',
                1;


        --------------------------------------------------
        -- 9. Атомарна фіксація підтвердження
        --
        -- Переданий секрет повинен відповідати тому,
        -- який бекенд отримав і перевірив.
        --------------------------------------------------

        SET @ConfirmedAtUtc = SYSUTCDATETIME();


        UPDATE dbo.DeliverySecret

        SET
            confirmedAtUtc = @ConfirmedAtUtc,

            confirmedByUserId = @ActorUserId

        WHERE deliverySecretId = @DeliverySecretId

          AND confirmedAtUtc IS NULL
          AND confirmedByUserId IS NULL

          AND DATALENGTH(confirmationTokenEncrypted) =
              DATALENGTH(@VerifiedTokenEncrypted)

          AND confirmationTokenEncrypted =
              @VerifiedTokenEncrypted;


        IF @@ROWCOUNT <> 1

            THROW 52312,
                N''Invalid, changed or already confirmed secret.'',
                1;


        --------------------------------------------------
        -- 10. Перевірка результуючого стану угоди
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND dealExecutionStatusCode =
                  @ResultStatus

              AND isActive = 1
              AND isLatestDeal = 1

              AND hasDealInconsistency = 0
              AND hasPaymentInconsistency = 0
              AND isExecutionBlocked = 0

              AND
              (
                  (
                      @StageCode = ''Handover''

                      AND isHandoverConfirmed = 1

                      AND handoverConfirmedByUserId =
                          @ActorUserId

                      AND isDeliveryConfirmed = 0
                  )
                  OR
                  (
                      @StageCode = ''Delivery''

                      AND isHandoverConfirmed = 1
                      AND isDeliveryConfirmed = 1

                      AND deliveryConfirmedByUserId =
                          @ActorUserId
                  )
              )
        )

            THROW 52313,
                N''Resulting deal state is inconsistent.'',
                1;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 11. Результат операції
        --------------------------------------------------

        SELECT
            @NegotiationId AS negotiationId,
            @NegotiationId AS collaborativeDealId,
            @StageCode AS confirmedStageCode,
            @ActorUserId AS confirmedByUserId,
            @ConfirmedAtUtc AS confirmedAtUtc,
            @ResultStatus AS dealExecutionStatusCode;

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.ConfirmDealDelivery';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.ConfirmDealDelivery

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @VerifiedTokenEncrypted VARBINARY(MAX)

AS
BEGIN

    SET NOCOUNT ON;

    EXEC dbo.ConfirmDealDeliveryStage

        @NegotiationId = @NegotiationId,

        @ActorUserId = @ActorUserId,

        @StageCode = ''Delivery'',

        @VerifiedTokenEncrypted =
            @VerifiedTokenEncrypted;

END;';

SET @phase=N'dbo.ConfirmDealHandover';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.ConfirmDealHandover

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @VerifiedTokenEncrypted VARBINARY(MAX)

AS
BEGIN

    SET NOCOUNT ON;

    EXEC dbo.ConfirmDealDeliveryStage

        @NegotiationId = @NegotiationId,

        @ActorUserId = @ActorUserId,

        @StageCode = ''Handover'',

        @VerifiedTokenEncrypted =
            @VerifiedTokenEncrypted;

END;';

SET @phase=N'dbo.ConfirmUserPhoneNumber';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.ConfirmUserPhoneNumber

    @UserId BIGINT,
    @PhoneNumber NVARCHAR(4000)

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    --------------------------------------------------
    -- Перевірка параметрів
    --------------------------------------------------

    IF @UserId IS NULL
       OR @PhoneNumber IS NULL

       OR DATALENGTH(@PhoneNumber)
            NOT BETWEEN 6 AND 32

       OR DATALENGTH(@PhoneNumber) <>
            LEN(@PhoneNumber) * 2

       OR LEFT(@PhoneNumber, 1) <> N''+''

       OR SUBSTRING(@PhoneNumber, 2, 1)
            COLLATE Latin1_General_100_BIN2
            NOT LIKE N''[1-9]''

       OR SUBSTRING(@PhoneNumber, 2, 4000)
            COLLATE Latin1_General_100_BIN2
            LIKE N''%[^0-9]%''

        THROW 52703,
            N''Invalid user identifier or phone number format.'',
            1;


    DECLARE @Result TABLE
    (
        userId BIGINT,
        phoneNumber NVARCHAR(32),
        phoneConfirmedAtUtc DATETIME2(7)
    );


    --------------------------------------------------
    -- Атомарне збереження номера та часу підтвердження
    --
    -- Повторне підтвердження того самого номера
    -- не змінює початковий час підтвердження.
    --------------------------------------------------

    BEGIN TRY

        UPDATE dbo.UserAccount

        SET
            phoneNumber = @PhoneNumber,

            phoneConfirmedAtUtc =
                CASE

                    WHEN phoneNumber = @PhoneNumber
                     AND phoneConfirmedAtUtc IS NOT NULL

                        THEN phoneConfirmedAtUtc

                    ELSE SYSUTCDATETIME()

                END

        OUTPUT
            inserted.userId,
            inserted.phoneNumber,
            inserted.phoneConfirmedAtUtc

        INTO @Result

        WHERE userId = @UserId
          AND isBlocked = 0;


        IF @@ROWCOUNT <> 1

            THROW 52704,
                N''User account is unavailable.'',
                1;

    END TRY

    BEGIN CATCH

        IF ERROR_NUMBER() IN (2601, 2627)

            THROW 52705,
                N''Phone number already belongs to another account.'',
                1;

        THROW;

    END CATCH;


    SELECT *
    FROM @Result;

END;';

SET @phase=N'dbo.CreateDealParticipant';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.CreateDealParticipant

    @InteractionContextId BIGINT,
    @ActorUserId BIGINT,

    @ParticipantSourceCode VARCHAR(64),

    @TrustedConnectionId BIGINT = NULL,
    @PhoneNumber NVARCHAR(4000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    --------------------------------------------------
    -- 1. Перевірка параметрів
    --------------------------------------------------

    IF @InteractionContextId IS NULL
       OR @ActorUserId IS NULL
       OR @ParticipantSourceCode IS NULL

       OR @ParticipantSourceCode NOT IN
       (
           ''DeliveryRequester'',
           ''TrustedConnection'',
           ''PhoneParticipant''
       )

        THROW 52903,
            N''Invalid participant parameters.'',
            1;


    IF
    (
        @ParticipantSourceCode = ''DeliveryRequester''

        AND
        (
            @TrustedConnectionId IS NOT NULL
            OR @PhoneNumber IS NOT NULL
        )
    )

    OR
    (
        @ParticipantSourceCode = ''TrustedConnection''

        AND
        (
            @TrustedConnectionId IS NULL
            OR @PhoneNumber IS NOT NULL
        )
    )

    OR
    (
        @ParticipantSourceCode = ''PhoneParticipant''

        AND
        (
            @TrustedConnectionId IS NOT NULL
            OR @PhoneNumber IS NULL
        )
    )

        THROW 52904,
            N''Invalid participant source parameters.'',
            1;


    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @RequesterUserId BIGINT;
    DECLARE @RequesterPhoneNumber NVARCHAR(32);

    DECLARE @ConnectedUserId BIGINT;

    DECLARE @PhoneParticipantId BIGINT;
    DECLARE @ParticipantId BIGINT;

    DECLARE @ParticipantStatusCode VARCHAR(64);


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 2. Блокування взаємодії
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52905,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 3. Перевірка особи замовника
        --------------------------------------------------

        SELECT
            @RequesterUserId =
                authorDeliveryRequesterUserId

        FROM dbo.DeliveryRequesterIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE deliveryRequesterIntentId = @RId;


        IF @RequesterUserId IS NULL
           OR @RequesterUserId <> @ActorUserId

            THROW 52906,
                N''Only the delivery requester may select participants.'',
                1;


        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @RequesterUserId
              AND isBlocked = 0
        )

            THROW 52907,
                N''Requester account is unavailable.'',
                1;


        --------------------------------------------------
        -- 4. Перевірка стану угоди
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE interactionContextId =
                  @InteractionContextId

              AND
              (
                  dealExecutionStatusCode = ''Fulfilled''

                  OR
                  (
                      isActive = 1

                      AND
                      (
                          isAgreed = 1
                          OR isLatestDeal = 0
                          OR hasDealInconsistency = 1
                          OR dealExecutionStatusCode IS NULL
                      )
                  )
              )
        )

            THROW 52908,
                N''Delivery participants cannot be selected in the current state.'',
                1;


        --------------------------------------------------
        -- 5. Джерело: сам замовник
        --------------------------------------------------

        IF @ParticipantSourceCode =
            ''DeliveryRequester''
        BEGIN

            INSERT INTO dbo.DealParticipant
            (
                deliveryRequesterUserId
            )
            VALUES
            (
                @RequesterUserId
            );

            SET @ParticipantId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

            SET @ParticipantStatusCode = ''Active'';

        END;


        --------------------------------------------------
        -- 6. Джерело: довірена особа
        --------------------------------------------------

        ELSE IF @ParticipantSourceCode =
            ''TrustedConnection''
        BEGIN

            SELECT
                @ConnectedUserId =
                    CASE

                        WHEN r.senderUserId =
                             @RequesterUserId

                            THEN r.receiverUserId

                        WHEN r.receiverUserId =
                             @RequesterUserId

                            THEN r.senderUserId

                    END

            FROM dbo.TrustedConnection AS c
                WITH (UPDLOCK, HOLDLOCK)

            JOIN dbo.TrustedConnectionRequest AS r

                ON r.requestId = c.causedRequestId

            WHERE c.causedRequestId =
                  @TrustedConnectionId

              AND c.terminatedAtUtc IS NULL
              AND c.terminatedByUserId IS NULL

              AND r.rejectedByUserId IS NULL;


            IF @ConnectedUserId IS NULL

                THROW 52909,
                    N''Trusted connection is unavailable or unrelated to requester.'',
                    1;


            IF NOT EXISTS
            (
                SELECT 1

                FROM dbo.UserAccount WITH (HOLDLOCK)

                WHERE userId = @ConnectedUserId
                  AND isBlocked = 0
            )

                THROW 52910,
                    N''Trusted participant account is unavailable.'',
                    1;


            INSERT INTO dbo.DealParticipant
            (
                trustedConnectionId
            )
            VALUES
            (
                @TrustedConnectionId
            );


            SET @ParticipantId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

            SET @ParticipantStatusCode = ''Active'';

        END;


        --------------------------------------------------
        -- 7. Джерело: номер телефону
        --------------------------------------------------

        ELSE IF @ParticipantSourceCode =
            ''PhoneParticipant''
        BEGIN

            IF DATALENGTH(@PhoneNumber)
                    NOT BETWEEN 6 AND 32

               OR DATALENGTH(@PhoneNumber) <>
                    LEN(@PhoneNumber) * 2

               OR LEFT(@PhoneNumber, 1) <> N''+''

               OR SUBSTRING(@PhoneNumber, 2, 1)
                    COLLATE Latin1_General_100_BIN2
                    NOT LIKE N''[1-9]''

               OR SUBSTRING(@PhoneNumber, 2, 4000)
                    COLLATE Latin1_General_100_BIN2
                    LIKE N''%[^0-9]%''

                THROW 52911,
                    N''Invalid phone number format.'',
                    1;


            SELECT
                @RequesterPhoneNumber = phoneNumber

            FROM dbo.UserAccount

            WHERE userId = @RequesterUserId;


            IF @PhoneNumber = @RequesterPhoneNumber

                THROW 52912,
                    N''Requester cannot invite their own phone number.'',
                    1;


            INSERT INTO dbo.DealPhoneParticipant
            (
                phoneNumber,
                requestedByUserId
            )
            VALUES
            (
                @PhoneNumber,
                @RequesterUserId
            );


            SET @PhoneParticipantId =
                CONVERT(BIGINT, SCOPE_IDENTITY());


            INSERT INTO dbo.DealParticipant
            (
                phoneConnectionId
            )
            VALUES
            (
                @PhoneParticipantId
            );


            SET @ParticipantId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

            SET @ParticipantStatusCode = ''Pending'';

        END;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 8. Результат створення
        --------------------------------------------------

        SELECT
            @ParticipantId AS participantId,
            @ParticipantSourceCode AS participantSourceCode,
            @ParticipantStatusCode AS participantStatusCode,

            @RequesterUserId AS requesterUserId,
            @TrustedConnectionId AS trustedConnectionId,
            @PhoneParticipantId AS phoneParticipantId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.CreateDelivererOrder';
EXEC sys.sp_executesql N'
-- Процедура для додавання Order-у в DelivererIntent
ALTER   PROCEDURE dbo.CreateDelivererOrder
    @AuthorDelivererUserId BIGINT,

    @StartLatitude FLOAT,
    @StartLongitude FLOAT,
    @EndLatitude FLOAT,
    @EndLongitude FLOAT,

    @DepartureTimeAtUtc DATETIME2(7),

    @AvailableMaxWeight DECIMAL(12,3) = NULL,
    @AvailableMaxLength DECIMAL(12,3) = NULL,
    @AvailableMaxDepth DECIMAL(12,3) = NULL,
    @AvailableMaxHeight DECIMAL(12,3) = NULL,

    @MinRewardReceived DECIMAL(18,2) = NULL,
    @MaxRewardReceived DECIMAL(18,2) = NULL,

    @SaveAsDraft BIT = 0
AS
BEGIN
    /*
        Створення звичайного Order кур''єра.

        Draft має пріоритет над політикою публікації.
        0 = Manual, 1 = Automatic.

        За відсутності UserSettings:
            використовується Manual.
    */

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Policy BIT = 0;
    DECLARE @InitialStatus VARCHAR(64);

    IF @SaveAsDraft IS NULL
        THROW 51010, N''SaveAsDraft cannot be NULL.'', 1;

    IF @StartLatitude IS NULL
       OR @StartLongitude IS NULL
       OR @EndLatitude IS NULL
       OR @EndLongitude IS NULL
       OR @StartLatitude NOT BETWEEN -90 AND 90
       OR @EndLatitude NOT BETWEEN -90 AND 90
       OR @StartLongitude NOT BETWEEN -180 AND 180
       OR @EndLongitude NOT BETWEEN -180 AND 180
        THROW 51011, N''Invalid coordinates.'', 1;

    IF @DepartureTimeAtUtc IS NULL
        THROW 51012, N''Departure time is required.'', 1;

    SELECT @Policy = orderPublishingPolicy
    FROM dbo.UserSettings
    WHERE userId = @AuthorDelivererUserId;

    SET @InitialStatus =
        CASE
            WHEN @SaveAsDraft = 1 THEN ''Draft''
            WHEN @Policy = 1 THEN ''Published''
            ELSE ''Private''
        END;

    INSERT INTO dbo.DelivererIntent
    (
        startingCoordinates,
        endCoordinates,
        availableMaxWeight,
        availableMaxLength,
        availableMaxDepth,
        availableMaxHeight,
        minRewardReceived,
        maxRewardReceived,
        departureTimeAtUtc,
        orderStatusCode,
        authorDelivererUserId
    )
    VALUES
    (
        geography::Point(
            @StartLatitude, @StartLongitude, 4326
        ),
        geography::Point(
            @EndLatitude, @EndLongitude, 4326
        ),
        @AvailableMaxWeight,
        @AvailableMaxLength,
        @AvailableMaxDepth,
        @AvailableMaxHeight,
        @MinRewardReceived,
        @MaxRewardReceived,
        @DepartureTimeAtUtc,
        @InitialStatus,
        @AuthorDelivererUserId
    );

    SELECT
        CAST(SCOPE_IDENTITY() AS BIGINT)
            AS delivererIntentId,
        @InitialStatus AS orderStatusCode;
END;';

SET @phase=N'dbo.CreateDeliveryRequesterOrder';
EXEC sys.sp_executesql N'
-- Процедура для додавання Order-у в DeliveryRequesterIntent
ALTER   PROCEDURE dbo.CreateDeliveryRequesterOrder
    @AuthorDeliveryRequesterUserId BIGINT,
    @DeliveryRequesterShipmentId BIGINT,

    @ReceivingLatitude FLOAT,
    @ReceivingLongitude FLOAT,
    @DestinationLatitude FLOAT,
    @DestinationLongitude FLOAT,

    @MinPriceWithoutCommission DECIMAL(18,2) = NULL,
    @MaxPriceWithoutCommission DECIMAL(18,2) = NULL,

    @SaveAsDraft BIT = 0
AS
BEGIN
    /*
        Створення звичайного Order замовника.

        Посилка повинна належати автору.
        Відповідність гарантує складений FK.

        Draft має пріоритет над політикою публікації.
    */

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Policy BIT = 0;
    DECLARE @InitialStatus VARCHAR(64);

    IF @SaveAsDraft IS NULL
        THROW 51013, N''SaveAsDraft cannot be NULL.'', 1;

    IF @ReceivingLatitude IS NULL
       OR @ReceivingLongitude IS NULL
       OR @DestinationLatitude IS NULL
       OR @DestinationLongitude IS NULL
       OR @ReceivingLatitude NOT BETWEEN -90 AND 90
       OR @DestinationLatitude NOT BETWEEN -90 AND 90
       OR @ReceivingLongitude NOT BETWEEN -180 AND 180
       OR @DestinationLongitude NOT BETWEEN -180 AND 180
        THROW 51014, N''Invalid coordinates.'', 1;

    SELECT @Policy = orderPublishingPolicy
    FROM dbo.UserSettings
    WHERE userId = @AuthorDeliveryRequesterUserId;

    SET @InitialStatus =
        CASE
            WHEN @SaveAsDraft = 1 THEN ''Draft''
            WHEN @Policy = 1 THEN ''Published''
            ELSE ''Private''
        END;

    INSERT INTO dbo.DeliveryRequesterIntent
    (
        receivingCoordinates,
        destinationCoordinates,
        minPriceWithoutCommission,
        maxPriceWithoutCommission,
        orderStatusCode,
        deliveryRequesterShipmentId,
        authorDeliveryRequesterUserId
    )
    VALUES
    (
        geography::Point(
            @ReceivingLatitude, @ReceivingLongitude, 4326
        ),
        geography::Point(
            @DestinationLatitude, @DestinationLongitude, 4326
        ),
        @MinPriceWithoutCommission,
        @MaxPriceWithoutCommission,
        @InitialStatus,
        @DeliveryRequesterShipmentId,
        @AuthorDeliveryRequesterUserId
    );

    SELECT
        CAST(SCOPE_IDENTITY() AS BIGINT)
            AS participantOrderId,
        @InitialStatus AS orderStatusCode;
END;';

SET @phase=N'dbo.CreateIdentityVerification';
EXEC sys.sp_executesql N'

--------------------------------------------------
-- Реєстрація результату верифікації
--------------------------------------------------

CREATE   PROCEDURE dbo.CreateIdentityVerification

    @ActorUserId BIGINT,
    @DocumentId BIGINT,
    @VerificationCode VARCHAR(64),
    @CheckedAtUtc DATETIME2(7),
    @ValidUntilUtc DATETIME2(7),
    @RequestId UNIQUEIDENTIFIER

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    --------------------------------------------------
    -- Валідація параметрів
    --------------------------------------------------

    IF @ActorUserId IS NULL
       OR @ActorUserId <= 0
       OR @DocumentId IS NULL
       OR @DocumentId <= 0
       OR @VerificationCode IS NULL
       OR @CheckedAtUtc IS NULL
       OR @RequestId IS NULL

        THROW 53601,
            N''Invalid verification parameters.'',
            1;


    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.VerificationOutcome
        WHERE verificationCode = @VerificationCode
    )
        THROW 53602,
            N''Unknown verification outcome.'',
            1;


    IF @CheckedAtUtc > SYSUTCDATETIME()

        THROW 53603,
            N''Invalid verification timestamp.'',
            1;


    IF @VerificationCode COLLATE Latin1_General_100_BIN2
        = ''Succeeded''
    BEGIN

        IF @ValidUntilUtc IS NULL
           OR @ValidUntilUtc <= @CheckedAtUtc

            THROW 53604,
                N''Invalid successful verification validity.'',
                1;

    END
    ELSE
    BEGIN

        IF @ValidUntilUtc IS NOT NULL

            THROW 53604,
                N''Failed verification cannot have a validity period.'',
                1;

    END;


    --------------------------------------------------
    -- Керування транзакцією
    --------------------------------------------------

    DECLARE @OwnTransaction BIT =
        CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    DECLARE @SavepointCreated BIT = 0;

    DECLARE @VerificationId BIGINT;


    BEGIN TRY

        IF @OwnTransaction = 1

            BEGIN TRANSACTION;

        ELSE
        BEGIN

            SAVE TRANSACTION IdentityVerificationSave;

            SET @SavepointCreated = 1;

        END;


        --------------------------------------------------
        -- Перевірка акаунта
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.UserAccount WITH (UPDLOCK, HOLDLOCK)
            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )
            THROW 53605,
                N''User account is unavailable.'',
                1;


        --------------------------------------------------
        -- Перевірка належності документа
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.ValidatedDocument WITH (UPDLOCK, HOLDLOCK)
            WHERE documentId = @DocumentId
              AND userId = @ActorUserId
        )
            THROW 53606,
                N''Document is unavailable or belongs to another user.'',
                1;


        --------------------------------------------------
        -- Перевірка ідемпотентності
        --------------------------------------------------

        SELECT
            @VerificationId = verificationId
        FROM dbo.IdentityVerification WITH (UPDLOCK, HOLDLOCK)
        WHERE documentId = @DocumentId
          AND requestId = @RequestId;


        IF @VerificationId IS NOT NULL
        BEGIN

            IF NOT EXISTS
            (
                SELECT 1
                FROM dbo.IdentityVerification
                WHERE verificationId = @VerificationId
                  AND verificationCode = @VerificationCode
                  AND checkedAtUtc = @CheckedAtUtc
                  AND
                  (
                      validUntilUtc = @ValidUntilUtc

                      OR
                      (
                          validUntilUtc IS NULL
                          AND @ValidUntilUtc IS NULL
                      )
                  )
            )
                THROW 53607,
                    N''Verification request already exists with different data.'',
                    1;

        END
        ELSE
        BEGIN

            --------------------------------------------------
            -- Реєстрація нового факту
            --------------------------------------------------

            INSERT INTO dbo.IdentityVerification
            (
                checkedAtUtc,
                validUntilUtc,
                verificationCode,
                documentId,
                requestId
            )
            VALUES
            (
                @CheckedAtUtc,
                @ValidUntilUtc,
                @VerificationCode,
                @DocumentId,
                @RequestId
            );

            SET @VerificationId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

        END;


        --------------------------------------------------
        -- Завершення транзакції
        --------------------------------------------------

        IF @OwnTransaction = 1
            COMMIT TRANSACTION;


        --------------------------------------------------
        -- Повернення зареєстрованого результату
        --------------------------------------------------

        SELECT
            verificationId,
            checkedAtUtc,
            validUntilUtc,
            verificationCode,
            documentId,
            requestId

        FROM dbo.IdentityVerification

        WHERE verificationId = @VerificationId;


    END TRY
    BEGIN CATCH

        IF @OwnTransaction = 1
           AND @@TRANCOUNT > 0

            ROLLBACK TRANSACTION;

        ELSE IF @OwnTransaction = 0
            AND @SavepointCreated = 1
            AND XACT_STATE() = 1

            ROLLBACK TRANSACTION IdentityVerificationSave;

        THROW;

    END CATCH;

END;
';

SET @phase=N'dbo.CreateInteractionContext';
EXEC sys.sp_executesql N'
    ALTER PROCEDURE dbo.CreateInteractionContext
        @RequestInitiatorCode VARCHAR(64),
        @InitiatorUserId BIGINT,
        @TargetOrderId BIGINT,
        @InitiatorOrderId BIGINT
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;

        IF @RequestInitiatorCode IS NULL
           OR @RequestInitiatorCode NOT IN
              (''Deliverer'', ''DeliveryRequester'')
            THROW 51020, N''Invalid initiator role.'', 1;

        IF @InitiatorUserId IS NULL
           OR @TargetOrderId IS NULL
           OR @InitiatorOrderId IS NULL
            THROW 51021,
                N''Initiator and both Orders are required.'',
                1;

        DECLARE @DelivererIntentId BIGINT;
        DECLARE @DeliveryRequesterIntentId BIGINT;
        DECLARE @InteractionContextId BIGINT;
        DECLARE @LockResult INT;

        IF @RequestInitiatorCode = ''Deliverer''
        BEGIN
            SET @DelivererIntentId = @InitiatorOrderId;
            SET @DeliveryRequesterIntentId = @TargetOrderId;
        END
        ELSE
        BEGIN
            SET @DelivererIntentId = @TargetOrderId;
            SET @DeliveryRequesterIntentId = @InitiatorOrderId;
        END;

        DECLARE @DResource NVARCHAR(255) = CONCAT(
            N''PassBy:Intent:D:'',
            CONVERT(NVARCHAR(20), @DelivererIntentId)
        );

        DECLARE @RResource NVARCHAR(255) = CONCAT(
            N''PassBy:Intent:R:'',
            CONVERT(NVARCHAR(20), @DeliveryRequesterIntentId)
        );

        BEGIN TRY
            BEGIN TRANSACTION;

            -- Єдиний порядок блокування: D -> R.

            EXEC @LockResult = sys.sp_getapplock
                @Resource = @DResource,
                @LockMode = ''Exclusive'',
                @LockOwner = ''Transaction'',
                @DbPrincipal = ''public'',
                @LockTimeout = 10000;

            IF @LockResult < 0
                THROW 51030, N''Failed to lock Order.'', 1;

            EXEC @LockResult = sys.sp_getapplock
                @Resource = @RResource,
                @LockMode = ''Exclusive'',
                @LockOwner = ''Transaction'',
                @DbPrincipal = ''public'',
                @LockTimeout = 10000;

            IF @LockResult < 0
                THROW 51031, N''Failed to lock second Order.'', 1;


            -- Ініціатор: кур''єр.

            IF @RequestInitiatorCode = ''Deliverer''
            BEGIN

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DeliveryRequesterIntent
                        WITH (UPDLOCK, HOLDLOCK)
                    WHERE deliveryRequesterIntentId = @TargetOrderId
                      AND orderStatusCode = ''Published''
                )
                    THROW 51023,
                        N''Target Order is not published.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.vDeliveryRequesterIntentDetails
                    WHERE deliveryRequesterIntentId = @TargetOrderId
                      AND isAvailableAsTarget = 1
                )
                    THROW 51024,
                        N''Target Order is unavailable.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DelivererIntent
                        WITH (UPDLOCK, HOLDLOCK)
                    WHERE delivererIntentId = @InitiatorOrderId
                      AND authorDelivererUserId = @InitiatorUserId
                      AND orderStatusCode IN (''Private'', ''Published'')
                )
                    THROW 51025, N''Invalid initiator Order.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.vDelivererIntentDetails
                    WHERE delivererIntentId = @InitiatorOrderId
                      AND isAvailableAsInitiator = 1
                )
                    THROW 51026,
                        N''Initiator Order is unavailable.'', 1;
            END

            -- Ініціатор: замовник перевезення.

            ELSE
            BEGIN

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DelivererIntent
                        WITH (UPDLOCK, HOLDLOCK)
                    WHERE delivererIntentId = @TargetOrderId
                      AND orderStatusCode = ''Published''
                )
                    THROW 51028,
                        N''Target Order is not published.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.vDelivererIntentDetails
                    WHERE delivererIntentId = @TargetOrderId
                      AND isAvailableAsTarget = 1
                )
                    THROW 51029,
                        N''Target Order is unavailable.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DeliveryRequesterIntent
                        WITH (UPDLOCK, HOLDLOCK)
                    WHERE deliveryRequesterIntentId = @InitiatorOrderId
                      AND authorDeliveryRequesterUserId = @InitiatorUserId
                      AND orderStatusCode IN (''Private'', ''Published'')
                )
                    THROW 51032, N''Invalid initiator Order.'', 1;

                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.vDeliveryRequesterIntentDetails
                    WHERE deliveryRequesterIntentId = @InitiatorOrderId
                      AND isAvailableAsInitiator = 1
                )
                    THROW 51033,
                        N''Initiator Order is unavailable.'', 1;
            END;


            -- Заборона взаємодії із самим собою.

            IF EXISTS (
                SELECT 1
                FROM dbo.DelivererIntent AS d
                INNER JOIN dbo.DeliveryRequesterIntent AS r
                    ON r.deliveryRequesterIntentId =
                        @DeliveryRequesterIntentId
                WHERE d.delivererIntentId = @DelivererIntentId
                  AND d.authorDelivererUserId =
                      r.authorDeliveryRequesterUserId
            )
                THROW 51035,
                    N''Self-interaction is not allowed.'', 1;


            -- Доступність обох акаунтів і відповідних ролей.
            -- Узгоджено з SearchCompatibleOrders / vUserPublicProfile.
            IF NOT EXISTS (
                SELECT 1 FROM dbo.vUserPublicProfile
                WHERE userId = @InitiatorUserId
                  AND roleCode = @RequestInitiatorCode
                  AND isAvailable = 1
            )
            BEGIN
                IF @RequestInitiatorCode = ''Deliverer''
                    THROW 51026, N''Initiator Order is unavailable.'', 1;
                ELSE
                    THROW 51033, N''Initiator Order is unavailable.'', 1;
            END;

            IF @RequestInitiatorCode = ''Deliverer''
            BEGIN
                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DeliveryRequesterIntent AS r
                    JOIN dbo.vUserPublicProfile AS p
                      ON p.userId = r.authorDeliveryRequesterUserId
                     AND p.roleCode = ''DeliveryRequester''
                     AND p.isAvailable = 1
                    WHERE r.deliveryRequesterIntentId = @TargetOrderId
                )
                    THROW 51024, N''Target Order is unavailable.'', 1;
            END
            ELSE
            BEGIN
                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.DelivererIntent AS d
                    JOIN dbo.vUserPublicProfile AS p
                      ON p.userId = d.authorDelivererUserId
                     AND p.roleCode = ''Deliverer''
                     AND p.isAvailable = 1
                    WHERE d.delivererIntentId = @TargetOrderId
                )
                    THROW 51029, N''Target Order is unavailable.'', 1;
            END;

            -- Створення взаємодії.

            INSERT INTO dbo.InteractionContext
            (
                delivererIntentId,
                deliveryRequesterIntentId,
                requestInitiatorCode,
                interactionStatusCode
            )
            VALUES
            (
                @DelivererIntentId,
                @DeliveryRequesterIntentId,
                @RequestInitiatorCode,
                ''Unilateral''
            );

            SET @InteractionContextId =
                CAST(SCOPE_IDENTITY() AS BIGINT);

            COMMIT TRANSACTION;

            SELECT
                @InteractionContextId AS interactionContextId,
                @DelivererIntentId AS delivererIntentId,
                @DeliveryRequesterIntentId
                    AS deliveryRequesterIntentId,
                ''Unilateral'' AS interactionStatusCode;

        END TRY
        BEGIN CATCH
            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            THROW;
        END CATCH;
    END;';

SET @phase=N'dbo.CreatePaymentOperationAttempt';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.CreatePaymentOperationAttempt

    @NegotiationId BIGINT,
    @OperationCode VARCHAR(64),
    @MerchantAccountId BIGINT,

    @WfpOperationType VARCHAR(64),

    @RequestedAmount DECIMAL(18,2),
    @Currency CHAR(3),
    @OrderReference NVARCHAR(100),

    @AttemptStatusCode VARCHAR(64),

    @ConfirmedAmount DECIMAL(18,2) = NULL,
    @WfpTransactionStatus VARCHAR(64) = NULL,

    @WfpReasonCode INT = NULL,
    @WfpReason NVARCHAR(MAX) = NULL,

    @WfpAuthCode VARCHAR(64) = NULL,
    @WfpProcessingDateUtc DATETIME2(7) = NULL,

    @ResponseReceivedAtUtc DATETIME2(7) = NULL,

    @WfpFee DECIMAL(18,2) = NULL,

    @MaskedCardNumber VARCHAR(32) = NULL,
    @CardType VARCHAR(40) = NULL,
    @PaymentSystem VARCHAR(64) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Перевірка структурної коректності
    --------------------------------------------------

    IF @NegotiationId IS NULL
       OR @MerchantAccountId IS NULL
       OR @OperationCode IS NULL

       OR NULLIF(TRIM(@WfpOperationType), '''') IS NULL

       OR @RequestedAmount IS NULL
       OR @RequestedAmount <= 0

       OR @Currency IS NULL
       OR LEN(TRIM(@Currency)) <> 3

       OR NULLIF(TRIM(@OrderReference), N'''') IS NULL

       OR @AttemptStatusCode IS NULL

        THROW 52422,
            N''Invalid payment attempt parameters.'',
            1;


    DECLARE @InteractionContextId BIGINT;
    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @NewAttemptId BIGINT;

    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 2. Визначення контексту
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;


        IF @InteractionContextId IS NULL

            THROW 52423,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 3. Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        --------------------------------------------------
        -- 4. Перевірка належності укладеній угоді
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.CollaborativeDeal
                WITH (UPDLOCK, HOLDLOCK)

            WHERE negotiationId = @NegotiationId
        )

            THROW 52424,
                N''Payment attempts require an agreed deal.'',
                1;


        --------------------------------------------------
        -- 5. Перевірка довідникових значень
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.PaymentOperationType
            WHERE operationCode = @OperationCode
        )

            THROW 52425,
                N''Unknown payment operation type.'',
                1;


        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.AttemptStatus
            WHERE attemptStatusCode = @AttemptStatusCode
        )

            THROW 52426,
                N''Unknown attempt status.'',
                1;


        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.MerchantAccount

            WHERE merchantAccountId =
                  @MerchantAccountId
        )

            THROW 52427,
                N''Merchant account not found.'',
                1;


        --------------------------------------------------
        -- 6. Реєстрація фактичного результату
        --
        -- Навмисно НЕ перевіряємо відповідність
        -- запланованій сумі, стану угоди,
        -- послідовності та результату операції.
        --
        -- Фінансовий факт повинен бути збережений.
        -- Семантична перевірка здійснюється VIEW.
        --------------------------------------------------

        INSERT INTO dbo.WFPOperationAttempt
        (
            wfpOperationType,
            wfpTransactionStatus,

            wfpReasonCode,
            wfpReason,

            requestedAmount,
            confirmedAmount,

            currency,

            wfpAuthCode,
            wfpProcessingDateUtc,
            responseReceivedAtUtc,

            orderReference,
            wfpFee,

            maskedCardNumber,
            cardType,
            paymentSystem,

            attemptStatusCode,
            merchantAccountId,
            operationCode,
            negotiationId
        )
        VALUES
        (
            @WfpOperationType,
            @WfpTransactionStatus,

            @WfpReasonCode,
            @WfpReason,

            @RequestedAmount,
            @ConfirmedAmount,

            @Currency,

            @WfpAuthCode,
            @WfpProcessingDateUtc,
            @ResponseReceivedAtUtc,

            @OrderReference,
            @WfpFee,

            @MaskedCardNumber,
            @CardType,
            @PaymentSystem,

            @AttemptStatusCode,
            @MerchantAccountId,
            @OperationCode,
            @NegotiationId
        );


        SET @NewAttemptId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 7. Результат реєстрації
        --------------------------------------------------

        SELECT
            @NewAttemptId AS attemptId,

            p.negotiationId,
            p.lastOperationCode,
            p.lastAttemptStatusCode,

            p.isAuthorizationSucceeded,
            p.isSettlementSucceeded,
            p.isCourierPayoutSucceeded,

            p.isAuthorizationCancellationSucceeded,
            p.isPaymentRefundSucceeded,

            p.isPaymentOutcomeUncertain,
            p.hasPaymentInconsistency,

            d.dealExecutionStatusCode,
            d.isExecutionBlocked,
            d.nextPaymentOperationCode

        FROM dbo.vDealPaymentState AS p

        JOIN dbo.vCollaborativeDealDetails AS d
            ON d.negotiationId = p.negotiationId

        WHERE p.negotiationId = @NegotiationId;

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.CreateReviewToUser';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.CreateReviewToUser

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,

    @Rating INT,

    @Comment NVARCHAR(MAX) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    --------------------------------------------------
    -- 1. Валідація параметрів
    --------------------------------------------------

    IF @NegotiationId IS NULL
       OR @ActorUserId IS NULL

        THROW 53003,
            N''Invalid review parameters.'',
            1;


    IF @Rating IS NULL
       OR @Rating NOT BETWEEN 1 AND 5

        THROW 53004,
            N''Rating must be between 1 and 5.'',
            1;


    SET @Comment =
        NULLIF(TRIM(@Comment), N'''');


    IF DATALENGTH(@Comment) > 4000

        THROW 53005,
            N''Review comment is too long.'',
            1;


    --------------------------------------------------
    -- 2. Локальні змінні
    --------------------------------------------------

    DECLARE @InteractionContextId BIGINT;

    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @TargetUserId BIGINT;
    DECLARE @TargetRoleCode VARCHAR(64);

    DECLARE @ReviewId BIGINT;


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 3. Визначення контексту взаємодії
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;


        IF @InteractionContextId IS NULL

            THROW 53006,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 4. Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        --------------------------------------------------
        -- 5. Перевірка акаунта автора
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )

            THROW 53007,
                N''Author account is unavailable.'',
                1;


        --------------------------------------------------
        -- 6. Запобігання повторному створенню
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.ReviewToUser
                WITH (UPDLOCK, HOLDLOCK)

            WHERE negotiationId = @NegotiationId

              AND authorUserId = @ActorUserId
        )

            THROW 53008,
                N''Author has already reviewed this deal.'',
                1;


        --------------------------------------------------
        -- 7. Перевірка права на створення відгуку
        --------------------------------------------------

        SELECT

            @TargetUserId = targetUserId,
            @TargetRoleCode = targetRoleCode

        FROM dbo.vDealReviewEligibility

        WHERE negotiationId = @NegotiationId

          AND authorUserId = @ActorUserId

          AND canCreateReview = 1;


        IF @TargetUserId IS NULL

            THROW 53009,
                N''Author is not eligible to review this deal.'',
                1;


        --------------------------------------------------
        -- 8. Фіксація відгуку
        --------------------------------------------------

        INSERT INTO dbo.ReviewToUser
        (
            negotiationId,

            authorUserId,
            targetUserId,

            rating,
            comment
        )
        VALUES
        (
            @NegotiationId,

            @ActorUserId,
            @TargetUserId,

            CONVERT(TINYINT, @Rating),
            @Comment
        );


        SET @ReviewId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 9. Повернення створеного відгуку
        --------------------------------------------------

        SELECT
            reviewId,
            negotiationId,

            authorUserId,
            targetUserId,

            @TargetRoleCode AS targetRoleCode,

            rating,
            comment,
            createdAtUtc

        FROM dbo.ReviewToUser

        WHERE reviewId = @ReviewId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        IF ERROR_NUMBER() IN (2601, 2627)

            THROW 53010,
                N''Duplicate review is not allowed.'',
                1;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.CreateTrustedConnectionRequest';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.CreateTrustedConnectionRequest

    @SenderUserId BIGINT,
    @ReceiverUserId BIGINT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @RequestId BIGINT;


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- Блокування пари
        --------------------------------------------------

        EXEC dbo.AcquireTrustedConnectionPairLock

            @FirstUserId = @SenderUserId,
            @SecondUserId = @ReceiverUserId;


        --------------------------------------------------
        -- Перевірка доступності користувачів
        --------------------------------------------------

        EXEC dbo.AssertTrustedConnectionUsersEligible

            @FirstUserId = @SenderUserId,
            @SecondUserId = @ReceiverUserId;


        --------------------------------------------------
        -- Запобігання дублюванню в обох напрямках
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vTrustedConnectionDetails

            WHERE connectionCode IN
            (
                ''Pending'',
                ''Active''
            )

            AND
            (
                (
                    initiatorUserId = @SenderUserId
                    AND receiverUserId = @ReceiverUserId
                )

                OR

                (
                    initiatorUserId = @ReceiverUserId
                    AND receiverUserId = @SenderUserId
                )
            )
        )

            THROW 52807,
                N''Pending request or active connection already exists.'',
                1;


        --------------------------------------------------
        -- Фіксація запиту
        --------------------------------------------------

        INSERT INTO dbo.TrustedConnectionRequest
        (
            senderUserId,
            receiverUserId
        )
        VALUES
        (
            @SenderUserId,
            @ReceiverUserId
        );


        SET @RequestId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        COMMIT TRANSACTION;


        SELECT *
        FROM dbo.vTrustedConnectionDetails
        WHERE requestId = @RequestId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.FailCollaborativeDeal';
EXEC sys.sp_executesql N'
ALTER   PROCEDURE dbo.FailCollaborativeDeal

    @CollaborativeDealId BIGINT,
    @ActorUserId BIGINT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Валідація параметрів
    --------------------------------------------------

    IF @CollaborativeDealId IS NULL
       OR @ActorUserId IS NULL

        THROW 52503,
            N''Invalid cancellation parameters.'',
            1;


    DECLARE @NegotiationId BIGINT =
        @CollaborativeDealId;

    DECLARE @InteractionContextId BIGINT;

    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DelivererUserId BIGINT;
    DECLARE @RequesterUserId BIGINT;

    DECLARE @CancelledAtUtc DATETIME2(7);


    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 2. Визначення контексту взаємодії
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;


        IF @InteractionContextId IS NULL

            THROW 52504,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 3. Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52505,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 4. Визначення сторін угоди
        --------------------------------------------------

        SELECT
            @DelivererUserId = authorDelivererUserId

        FROM dbo.DelivererIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE delivererIntentId = @DId;


        SELECT
            @RequesterUserId = authorDeliveryRequesterUserId

        FROM dbo.DeliveryRequesterIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE deliveryRequesterIntentId = @RId;


        IF @DelivererUserId IS NULL
           OR @RequesterUserId IS NULL

            THROW 52506,
                N''Linked intents not found.'',
                1;


        IF @ActorUserId NOT IN
        (
            @DelivererUserId,
            @RequesterUserId
        )

            THROW 52507,
                N''Actor does not participate in the negotiation.'',
                1;


        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )

            THROW 52508,
                N''Actor account is unavailable.'',
                1;


        --------------------------------------------------
        -- 5. Блокування переговорів
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DealNegotiation
                WITH (UPDLOCK, HOLDLOCK)

            WHERE negotiationId = @NegotiationId
              AND interactionContextId =
                  @InteractionContextId

              AND cancelledAtUtc IS NULL
        )

            THROW 52509,
                N''Negotiation is unavailable or already cancelled.'',
                1;


        --------------------------------------------------
        -- 6. Перевірка життєвого циклу
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND isActive = 1
              AND isLatestDeal = 1

              AND dealExecutionStatusCode IN
              (
                  ''Draft'',
                  ''AwaitingPaymentMethodSelection'',
                  ''AwaitingPaymentAuthorization'',
                  ''AwaitingHandover''
              )

              AND hasDealInconsistency = 0
              AND hasPaymentInconsistency = 0
              AND isPaymentOutcomeUncertain = 0

              AND isHandoverConfirmed = 0
              AND isDeliveryConfirmed = 0

              AND isSettlementSucceeded = 0
              AND isCourierPayoutSucceeded = 0
              AND isPaymentRefundSucceeded = 0
        )

            THROW 52510,
                N''Current deal state does not allow cancellation.'',
                1;


        --------------------------------------------------
        -- 7. Перевірка фінансових зобов''язань
        --
        -- Якщо кошти були зарезервовані,
        -- їх резервування має бути скасовано.
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND isAuthorizationSucceeded = 1

              AND isAuthorizationCancellationSucceeded = 0
        )

            THROW 52511,
                N''Payment authorization must be cancelled first.'',
                1;


        --------------------------------------------------
        -- 8. Перевірка блокування виконання
        --
        -- Виняток: успішне скасування авторизації.
        -- Воно блокує доставку, але не скасування угоди.
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId
              AND isExecutionBlocked = 1

              AND isAuthorizationCancellationSucceeded = 0
        )

            THROW 52512,
                N''Deal execution is blocked by inconsistent facts.'',
                1;


        --------------------------------------------------
        -- 9. Фіксація факту скасування
        --------------------------------------------------

        SET @CancelledAtUtc = SYSUTCDATETIME();


        UPDATE dbo.DealNegotiation

        SET
            cancelledAtUtc = @CancelledAtUtc,
            cancelledByUserId = @ActorUserId

        WHERE negotiationId = @NegotiationId

          AND cancelledAtUtc IS NULL
          AND cancelledByUserId IS NULL;


        IF @@ROWCOUNT <> 1

            THROW 52513,
                N''Negotiation cancellation failed.'',
                1;


        --------------------------------------------------
        -- 10. Перевірка результуючого стану
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND dealExecutionStatusCode = ''Failed''

              AND isActive = 0
              AND isFinalized = 1
              AND isLatestDeal = 1

              AND cancelledByUserId = @ActorUserId

              AND hasDealInconsistency = 0
              AND hasPaymentInconsistency = 0
              AND isPaymentOutcomeUncertain = 0
              AND isExecutionBlocked = 0
        )

            THROW 52514,
                N''Resulting cancellation state is inconsistent.'',
                1;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 11. Результат операції
        --------------------------------------------------

        SELECT
            @NegotiationId AS negotiationId,
            @NegotiationId AS collaborativeDealId,
            @ActorUserId AS cancelledByUserId,
            @CancelledAtUtc AS cancelledAtUtc,
            ''Failed'' AS dealExecutionStatusCode;

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.FindUserByConfirmedPhoneNumber';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.FindUserByConfirmedPhoneNumber

    @ActorUserId BIGINT,
    @PhoneNumber NVARCHAR(4000)

AS
BEGIN

    SET NOCOUNT ON;


    --------------------------------------------------
    -- Перевірка параметрів
    --------------------------------------------------

    IF @ActorUserId IS NULL
       OR @PhoneNumber IS NULL

       OR DATALENGTH(@PhoneNumber)
            NOT BETWEEN 6 AND 32

       OR DATALENGTH(@PhoneNumber) <>
            LEN(@PhoneNumber) * 2

       OR LEFT(@PhoneNumber, 1) <> N''+''

       OR SUBSTRING(@PhoneNumber, 2, 1)
            COLLATE Latin1_General_100_BIN2
            NOT LIKE N''[1-9]''

       OR SUBSTRING(@PhoneNumber, 2, 4000)
            COLLATE Latin1_General_100_BIN2
            LIKE N''%[^0-9]%''

        THROW 52706,
            N''Invalid search parameters.'',
            1;


    --------------------------------------------------
    -- Перевірка акаунта ініціатора пошуку
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.UserAccount

        WHERE userId = @ActorUserId
          AND isBlocked = 0
    )

        THROW 52707,
            N''Actor account is unavailable.'',
            1;


    --------------------------------------------------
    -- Точний пошук за наявним унікальним індексом
    --------------------------------------------------

    SELECT
        userId

    FROM dbo.UserAccount

    WHERE phoneNumber =
          CONVERT(NVARCHAR(32), @PhoneNumber)

      AND phoneConfirmedAtUtc IS NOT NULL

      AND isBlocked = 0

      AND userId <> @ActorUserId;

END;';

SET @phase=N'dbo.GetDealDeliverySecretForVerification';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.GetDealDeliverySecretForVerification

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @StageCode VARCHAR(16)

AS
BEGIN
    SET NOCOUNT ON;

    IF @NegotiationId IS NULL
       OR @ActorUserId IS NULL
       OR @StageCode IS NULL
       OR @StageCode NOT IN (''Handover'', ''Delivery'')

        THROW 52303, N''Invalid parameters.'', 1;


    SELECT
        d.negotiationId,
        s.deliverySecretId,
        s.confirmationTokenEncrypted

    FROM dbo.CollaborativeDeal AS d

    JOIN dbo.vCollaborativeDealDetails AS v
        ON v.negotiationId = d.negotiationId

    JOIN dbo.InteractionContext AS ic
        ON ic.interactionContextId = v.interactionContextId

    JOIN dbo.UserAccount AS u
        ON u.userId = v.authorDelivererUserId

    JOIN dbo.DeliverySecret AS s
        ON s.deliverySecretId =
            CASE @StageCode
                WHEN ''Handover''
                    THEN d.startDeliverySecretId
                WHEN ''Delivery''
                    THEN d.finishDeliverySecretId
            END

    WHERE d.negotiationId = @NegotiationId

      AND v.authorDelivererUserId = @ActorUserId
      AND u.isBlocked = 0

      AND ic.interactionStatusCode = ''Mutual''

      AND v.isAgreed = 1
      AND v.isActive = 1
      AND v.isLatestDeal = 1
      AND v.isExecutionBlocked = 0

      AND v.isAuthorizationSucceeded = 1
      AND s.confirmedAtUtc IS NULL

      AND
      (
          (
              @StageCode = ''Handover''
              AND v.dealExecutionStatusCode = ''AwaitingHandover''
          )
          OR
          (
              @StageCode = ''Delivery''
              AND v.dealExecutionStatusCode = ''InTransit''
          )
      );

    IF @@ROWCOUNT <> 1
        THROW 52304,
            N''Delivery secret is unavailable.'',
            1;
END;';

SET @phase=N'dbo.GetNextDealPaymentOperation';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.GetNextDealPaymentOperation

    @NegotiationId BIGINT,
    @MerchantAccountId BIGINT,
    @CancelAuthorization BIT = 0

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @NegotiationId IS NULL
       OR @MerchantAccountId IS NULL
       OR @CancelAuthorization IS NULL

        THROW 52409,
            N''Invalid payment operation parameters.'',
            1;


    DECLARE @InteractionContextId BIGINT;
    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DealStatus VARCHAR(64);
    DECLARE @OperationCode VARCHAR(64);

    DECLARE @RequestedAmount DECIMAL(18,2);
    DECLARE @Currency CHAR(3);
    DECLARE @OrderReference NVARCHAR(100);

    DECLARE @PriceWithoutCommission DECIMAL(18,2);
    DECLARE @PriceWithCommission DECIMAL(18,2);

    DECLARE @RequesterPaymentMethodId BIGINT;
    DECLARE @DelivererPaymentMethodId BIGINT;

    DECLARE @AuthorizationMerchantId BIGINT;

    DECLARE @IsAuthorizationSucceeded BIT;
    DECLARE @IsSettlementSucceeded BIT;
    DECLARE @IsHandoverConfirmed BIT;
    DECLARE @IsDeliveryConfirmed BIT;

    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 1. Визначення контексту
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;

        IF @InteractionContextId IS NULL

            THROW 52410,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 2. Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52411,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 3. Отримання поточного стану угоди
        --------------------------------------------------

        SELECT
            @DealStatus = dealExecutionStatusCode,
            @OperationCode = nextPaymentOperationCode,

            @PriceWithoutCommission =
                finalPriceWithoutCommission,

            @PriceWithCommission =
                finalPriceWithCommission,

            @Currency = currency,
            @OrderReference = orderReference,

            @IsAuthorizationSucceeded =
                isAuthorizationSucceeded,

            @IsSettlementSucceeded =
                isSettlementSucceeded,

            @IsHandoverConfirmed =
                isHandoverConfirmed,

            @IsDeliveryConfirmed =
                isDeliveryConfirmed

        FROM dbo.vCollaborativeDealDetails

        WHERE negotiationId = @NegotiationId

          AND isAgreed = 1
          AND isActive = 1
          AND isLatestDeal = 1

          AND isExecutionBlocked = 0
          AND hasDealInconsistency = 0
          AND hasPaymentInconsistency = 0

          AND isPaymentOutcomeUncertain = 0
          AND cancelledAtUtc IS NULL;


        IF @DealStatus IS NULL

            THROW 52412,
                N''Deal is not available for payment execution.'',
                1;


        --------------------------------------------------
        -- 4. Визначення альтернативної гілки оплати
        --------------------------------------------------

        IF @CancelAuthorization = 1
        BEGIN

            IF @DealStatus <> ''AwaitingHandover''
               OR @IsAuthorizationSucceeded <> 1
               OR @IsSettlementSucceeded <> 0
               OR @IsHandoverConfirmed <> 0

                THROW 52413,
                    N''Authorization cannot be cancelled.'',
                    1;

            SET @OperationCode =
                ''AuthorizationCancellation'';

        END;


        IF @OperationCode IS NULL

            THROW 52414,
                N''No available payment operation.'',
                1;


        --------------------------------------------------
        -- 5. Отримання актуальних способів оплати
        --------------------------------------------------

        SELECT
            @RequesterPaymentMethodId = paymentMethodId

        FROM dbo.vDealSelectedPaymentMethod

        WHERE negotiationId = @NegotiationId

          AND interactionParticipantRoleCode =
              ''DeliveryRequester''

          AND isPaymentActive = 1;


        SELECT
            @DelivererPaymentMethodId = paymentMethodId

        FROM dbo.vDealSelectedPaymentMethod

        WHERE negotiationId = @NegotiationId

          AND interactionParticipantRoleCode =
              ''Deliverer''

          AND isPaymentActive = 1;


        --------------------------------------------------
        -- 6. Перевірка допустимості конкретної операції
        --------------------------------------------------

        IF @OperationCode = ''Authorization''
        BEGIN

            IF @DealStatus <>
                   ''AwaitingPaymentAuthorization''

               OR @RequesterPaymentMethodId IS NULL
               OR @DelivererPaymentMethodId IS NULL

                THROW 52415,
                    N''Payment authorization is not available.'',
                    1;

        END

        ELSE IF @OperationCode = ''Settlement''
        BEGIN

            IF @DealStatus <> ''AwaitingPayout''
               OR @IsAuthorizationSucceeded <> 1
               OR @IsDeliveryConfirmed <> 1
               OR @IsSettlementSucceeded <> 0

                THROW 52416,
                    N''Settlement is not available.'',
                    1;

        END

        ELSE IF @OperationCode = ''CourierPayout''
        BEGIN

            IF @DealStatus <> ''AwaitingPayout''
               OR @IsDeliveryConfirmed <> 1
               OR @IsSettlementSucceeded <> 1
               OR @DelivererPaymentMethodId IS NULL

                THROW 52417,
                    N''Courier payout is not available.'',
                    1;

        END

        ELSE IF @OperationCode <>
                    ''AuthorizationCancellation''

            THROW 52418,
                N''Unsupported payment operation.'',
                1;


        --------------------------------------------------
        -- 7. Перевірка мерчанта
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.MerchantAccount

            WHERE merchantAccountId =
                  @MerchantAccountId
        )

            THROW 52419,
                N''Merchant account not found.'',
                1;


        --------------------------------------------------
        -- 8. Збереження платіжного контексту
        --
        -- Settlement та Cancellation виконуються
        -- через мерчанта початкової авторизації.
        --------------------------------------------------

        IF @OperationCode IN
        (
            ''Settlement'',
            ''AuthorizationCancellation''
        )
        BEGIN

            SELECT TOP (1)
                @AuthorizationMerchantId =
                    merchantAccountId

            FROM dbo.WFPOperationAttempt

            WHERE negotiationId = @NegotiationId
              AND operationCode = ''Authorization''
              AND attemptStatusCode = ''Succeeded''

            ORDER BY
                createdAtUtc DESC,
                attemptId DESC;


            IF @AuthorizationMerchantId IS NULL
               OR @AuthorizationMerchantId <>
                    @MerchantAccountId

                THROW 52420,
                    N''Payment operation requires the original authorization merchant.'',
                    1;

        END;


        --------------------------------------------------
        -- 9. Визначення суми операції
        --------------------------------------------------

        SET @RequestedAmount =
            CASE
                WHEN @OperationCode = ''CourierPayout''
                    THEN @PriceWithoutCommission

                ELSE @PriceWithCommission
            END;


        IF @RequestedAmount IS NULL
           OR @RequestedAmount <= 0
           OR @Currency IS NULL
           OR @OrderReference IS NULL

            THROW 52421,
                N''Invalid financial terms.'',
                1;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 10. Повернення параметрів наступної операції
        --------------------------------------------------

        SELECT
            @NegotiationId AS negotiationId,
            @OperationCode AS operationCode,

            @MerchantAccountId AS merchantAccountId,

            @RequestedAmount AS requestedAmount,
            @Currency AS currency,
            @OrderReference AS orderReference,

            @RequesterPaymentMethodId
                AS requesterPaymentMethodId,

            @DelivererPaymentMethodId
                AS delivererPaymentMethodId;

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.GetUserTrustedConnections';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.GetUserTrustedConnections

    @UserId BIGINT,
    @ConnectionCode VARCHAR(64) = NULL

AS
BEGIN

    SET NOCOUNT ON;


    IF @UserId IS NULL

        THROW 52824,
            N''User identifier is required.'',
            1;


    IF @ConnectionCode IS NOT NULL

       AND NOT EXISTS
       (
           SELECT 1
           FROM dbo.ConnectionStatusCode

           WHERE connectionCode = @ConnectionCode
       )

        THROW 52825,
            N''Unknown connection status.'',
            1;


    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.UserAccount

        WHERE userId = @UserId
          AND isBlocked = 0
    )

        THROW 52826,
            N''User account is unavailable.'',
            1;


    SELECT
        @UserId AS userId,

        CASE
            WHEN initiatorUserId = @UserId
                THEN receiverUserId

            ELSE initiatorUserId
        END AS connectedUserId,


        CASE
            WHEN initiatorUserId = @UserId
                THEN ''Outgoing''

            ELSE ''Incoming''
        END AS requestDirection,


        requestId,
        connectionId,

        connectionCode,

        initiatorUserId,
        receiverUserId,

        requestSendedAtUtc,
        rejectedByUserId,

        connectionCreatedAtUtc,

        terminatedAtUtc,
        terminatedByUserId


    FROM dbo.vTrustedConnectionDetails

    WHERE
    (
        initiatorUserId = @UserId
        OR receiverUserId = @UserId
    )

    AND
    (
        @ConnectionCode IS NULL
        OR connectionCode = @ConnectionCode
    )

    ORDER BY
        requestSendedAtUtc DESC,
        requestId DESC;

END;';

SET @phase=N'dbo.ProposeDealRevision';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.ProposeDealRevision

    @InteractionContextId BIGINT,
    @ActorUserId BIGINT,
    @ChangesJson NVARCHAR(MAX),
    @ExpectedRevisionId BIGINT = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    --------------------------------------------------
    -- 1. Валідація вхідних параметрів
    --------------------------------------------------

    IF @InteractionContextId IS NULL
       OR @ActorUserId IS NULL
       OR ISNULL(ISJSON(@ChangesJson, OBJECT), 0) <> 1

        THROW 52103,
            N''Invalid proposal parameters.'',
            1;


    DECLARE @RawChanges TABLE
    (
        fieldCode NVARCHAR(4000),
        fieldValue NVARCHAR(MAX),
        jsonType INT
    );

    INSERT INTO @RawChanges
    SELECT [key], [value], [type]
    FROM OPENJSON(@ChangesJson);


    IF NOT EXISTS (SELECT 1 FROM @RawChanges)

        THROW 52104,
            N''Proposal must contain at least one change.'',
            1;


    IF EXISTS
    (
        SELECT 1
        FROM @RawChanges
        WHERE jsonType NOT IN (1, 2)
           OR DATALENGTH(fieldCode) > 128
           OR DATALENGTH(fieldValue) > 8000
           OR NULLIF(LTRIM(RTRIM(fieldValue)), N'''') IS NULL
    )

        THROW 52105,
            N''Invalid field value or field format.'',
            1;


    IF EXISTS
    (
        SELECT fieldCode COLLATE DATABASE_DEFAULT
        FROM @RawChanges
        GROUP BY fieldCode COLLATE DATABASE_DEFAULT
        HAVING COUNT(*) > 1
    )

        THROW 52106,
            N''Duplicate fields in proposal.'',
            1;


    --------------------------------------------------
    -- 2. Локальні змінні
    --------------------------------------------------

    DECLARE @Changes TABLE
    (
        fieldCode VARCHAR(64) COLLATE DATABASE_DEFAULT
            PRIMARY KEY,

        newFieldValue NVARCHAR(MAX) NOT NULL
    );

    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DelivererUserId BIGINT;
    DECLARE @RequesterUserId BIGINT;

    DECLARE @DStatus VARCHAR(64);
    DECLARE @RStatus VARCHAR(64);

    DECLARE @ActorRole VARCHAR(64);

    DECLARE @NegotiationId BIGINT;
    DECLARE @CurrentRevisionId BIGINT;
    DECLARE @NewRevisionId BIGINT;

    DECLARE @CurrentDealStatus VARCHAR(64);
    DECLARE @HasDealInconsistency BIT;

    DECLARE @CoordinateText NVARCHAR(MAX);
    DECLARE @Coordinates GEOGRAPHY;

    DECLARE @SenderParticipantId BIGINT;
    DECLARE @ReceiverParticipantId BIGINT;


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 3. Блокування пов''язаних Order
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        --------------------------------------------------
        -- 4. Перевірка стану взаємодії
        --------------------------------------------------

        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52107,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 5. Визначення сторін переговорів
        --------------------------------------------------

        SELECT
            @DelivererUserId = authorDelivererUserId,
            @DStatus = orderStatusCode

        FROM dbo.DelivererIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE delivererIntentId = @DId;


        SELECT
            @RequesterUserId = authorDeliveryRequesterUserId,
            @RStatus = orderStatusCode

        FROM dbo.DeliveryRequesterIntent
            WITH (UPDLOCK, HOLDLOCK)

        WHERE deliveryRequesterIntentId = @RId;


        IF @DelivererUserId IS NULL
           OR @RequesterUserId IS NULL

            THROW 52108,
                N''Linked intents not found.'',
                1;


        SET @ActorRole =
            CASE
                WHEN @ActorUserId = @DelivererUserId
                    THEN ''Deliverer''

                WHEN @ActorUserId = @RequesterUserId
                    THEN ''DeliveryRequester''
            END;


        IF @ActorRole IS NULL

            THROW 52109,
                N''Actor does not participate in the interaction.'',
                1;


        IF @DStatus NOT IN (''Private'', ''Published'')
           OR @RStatus NOT IN (''Private'', ''Published'')

            THROW 52110,
                N''Intents are not eligible for negotiation.'',
                1;


        --------------------------------------------------
        -- 6. Перевірка метаданих та прав автора
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM @RawChanges AS c

            LEFT JOIN dbo.DealEditableFields AS f
                ON f.fieldCode =
                   c.fieldCode COLLATE DATABASE_DEFAULT

            WHERE f.fieldCode IS NULL
        )

            THROW 52111,
                N''Unknown or non-editable deal field.'',
                1;


        IF EXISTS
        (
            SELECT 1

            FROM @RawChanges AS c

            JOIN dbo.DealEditableFields AS f
                ON f.fieldCode =
                   c.fieldCode COLLATE DATABASE_DEFAULT

            WHERE f.proposerCode NOT IN
            (
                @ActorRole,
                ''Both''
            )
        )

            THROW 52112,
                N''Actor cannot propose changes to this field.'',
                1;


        INSERT INTO @Changes
        (
            fieldCode,
            newFieldValue
        )
        SELECT
            f.fieldCode,
            c.fieldValue

        FROM @RawChanges AS c

        JOIN dbo.DealEditableFields AS f
            ON f.fieldCode =
               c.fieldCode COLLATE DATABASE_DEFAULT;


        --------------------------------------------------
        -- 7. Валідація підтримуваних типів умов
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1
            FROM @Changes
            WHERE fieldCode NOT IN
            (
                ''PriceWithoutCommission'',
                ''receivingCoordinates'',
                ''destinationCoordinates'',
                ''Sender'',
                ''Receiver''
            )
        )

            THROW 52113,
                N''Field validation is not implemented.'',
                1;


        -- Ціна

        IF EXISTS
        (
            SELECT 1
            FROM @Changes
            WHERE fieldCode = ''PriceWithoutCommission''
              AND
              (
                  TRY_CONVERT(DECIMAL(18,2), newFieldValue)
                      IS NULL

                  OR TRY_CONVERT(DECIMAL(18,2), newFieldValue)
                      <= 0
              )
        )

            THROW 52114,
                N''Invalid deal price.'',
                1;


        UPDATE @Changes

        SET newFieldValue = CONVERT
        (
            NVARCHAR(100),
            CONVERT(DECIMAL(18,2), newFieldValue)
        )

        WHERE fieldCode = ''PriceWithoutCommission'';


        -- Ідентифікатори учасників доставки

        IF EXISTS
        (
            SELECT 1
            FROM @Changes
            WHERE fieldCode IN (''Sender'', ''Receiver'')
              AND
              (
                  TRY_CONVERT(BIGINT, newFieldValue) IS NULL

                  OR TRY_CONVERT(BIGINT, newFieldValue) <= 0
              )
        )

            THROW 52115,
                N''Invalid participant identifier.'',
                1;


        UPDATE @Changes

        SET newFieldValue = CONVERT
        (
            NVARCHAR(20),
            CONVERT(BIGINT, newFieldValue)
        )

        WHERE fieldCode IN (''Sender'', ''Receiver'');


        --------------------------------------------------
        -- 8. Валідація та нормалізація координат
        --------------------------------------------------

        SELECT @CoordinateText = newFieldValue
        FROM @Changes
        WHERE fieldCode = ''receivingCoordinates'';


        IF @CoordinateText IS NOT NULL
        BEGIN

            SET @Coordinates =
                geography::STGeomFromText(
                    @CoordinateText,
                    4326
                );

            IF @Coordinates.STGeometryType() <> N''Point''
               OR @Coordinates.STIsEmpty() = 1

                THROW 52116,
                    N''Invalid receiving coordinates.'',
                    1;

            UPDATE @Changes
            SET newFieldValue = @Coordinates.STAsText()
            WHERE fieldCode = ''receivingCoordinates'';

        END;


        SET @CoordinateText = NULL;


        SELECT @CoordinateText = newFieldValue
        FROM @Changes
        WHERE fieldCode = ''destinationCoordinates'';


        IF @CoordinateText IS NOT NULL
        BEGIN

            SET @Coordinates =
                geography::STGeomFromText(
                    @CoordinateText,
                    4326
                );

            IF @Coordinates.STGeometryType() <> N''Point''
               OR @Coordinates.STIsEmpty() = 1

                THROW 52117,
                    N''Invalid destination coordinates.'',
                    1;

            UPDATE @Changes
            SET newFieldValue = @Coordinates.STAsText()
            WHERE fieldCode = ''destinationCoordinates'';

        END;


        --------------------------------------------------
        -- 9. Перевірка множинності угод
        --
        -- Взаємодія може містити декілька угод,
        -- але активною може бути лише одна.
        --------------------------------------------------

        IF
        (
            SELECT COUNT_BIG(*)

            FROM dbo.vCollaborativeDealDetails

            WHERE interactionContextId =
                  @InteractionContextId

              AND isActive = 1

        ) > 1

            THROW 52118,
                N''Multiple active negotiations detected.'',
                1;


        --------------------------------------------------
        -- 10. Перевірка хронологічного інваріанта
        --
        -- Активною може бути лише остання угода
        -- в межах відповідної взаємодії.
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE interactionContextId =
                  @InteractionContextId

              AND isActive = 1
              AND isLatestDeal = 0
        )

            THROW 52127,
                N''Only the latest deal may be active.'',
                1;


        --------------------------------------------------
        -- 11. Отримання поточних активних переговорів
        --------------------------------------------------

        SELECT
            @NegotiationId = negotiationId,
            @CurrentRevisionId = latestRevisionId,
            @CurrentDealStatus = dealExecutionStatusCode,
            @HasDealInconsistency = hasDealInconsistency

        FROM dbo.vCollaborativeDealDetails

        WHERE interactionContextId =
              @InteractionContextId

          AND isActive = 1
          AND isLatestDeal = 1;


        --------------------------------------------------
        -- 12. Перевірка доступності Order
        --
        -- Заборонено формування переговорів,
        -- якщо один із Order вже виконано або
        -- зарезервовано іншою активною угодою.
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails AS d

            WHERE
            (
                d.delivererIntentId = @DId
                OR
                d.deliveryRequesterIntentId = @RId
            )

            AND
            (
                d.dealExecutionStatusCode = ''Fulfilled''

                OR
                (
                    d.isActive = 1

                    AND
                    (
                        @NegotiationId IS NULL
                        OR d.negotiationId <> @NegotiationId
                    )
                )
            )
        )

            THROW 52119,
                N''At least one intent is reserved or fulfilled.'',
                1;


        --------------------------------------------------
        -- 13. Створення або продовження переговорів
        --------------------------------------------------

        IF @NegotiationId IS NULL
        BEGIN

            -- Нова угода в межах взаємодії.

            IF @ExpectedRevisionId IS NOT NULL

                THROW 52120,
                    N''Expected negotiation is no longer active.'',
                    1;


            INSERT INTO dbo.DealNegotiation
            (
                interactionContextId
            )
            VALUES
            (
                @InteractionContextId
            );

            SET @NegotiationId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

        END

        ELSE
        BEGIN

            -- Продовження поточних переговорів.

            IF @CurrentDealStatus IS NULL
               OR @CurrentDealStatus <> ''Draft''
               OR @HasDealInconsistency <> 0

                THROW 52121,
                    N''Negotiation cannot be revised.'',
                    1;


            -- Захист від редагування застарілої редакції.

            IF @ExpectedRevisionId IS NULL
               OR @CurrentRevisionId IS NULL
               OR @ExpectedRevisionId <> @CurrentRevisionId

                THROW 52122,
                    N''Expected revision is outdated.'',
                    1;

        END;


        --------------------------------------------------
        -- 14. Видалення незмінених умов із пропозиції
        --------------------------------------------------

        DELETE proposed

        FROM @Changes AS proposed

        CROSS APPLY
        (
            SELECT TOP (1)
                c.newFieldValue

            FROM dbo.DealRevision AS r

            JOIN dbo.DealRevisionChange AS c
                ON c.revisionId = r.revisionId

            WHERE r.negotiationId = @NegotiationId
              AND c.fieldCode = proposed.fieldCode

            ORDER BY
                r.createdAtUtc DESC,
                r.revisionId DESC

        ) AS previous

        WHERE proposed.newFieldValue =
              previous.newFieldValue;


        IF NOT EXISTS (SELECT 1 FROM @Changes)

            THROW 52123,
                N''Proposal does not change current terms.'',
                1;


        --------------------------------------------------
        -- 15. Створення нової редакції
        --------------------------------------------------

        INSERT INTO dbo.DealRevision
        (
            negotiationId,
            authorUserId
        )
        VALUES
        (
            @NegotiationId,
            @ActorUserId
        );


        SET @NewRevisionId =
            CONVERT(BIGINT, SCOPE_IDENTITY());


        INSERT INTO dbo.DealRevisionChange
        (
            revisionId,
            fieldCode,
            newFieldValue
        )
        SELECT
            @NewRevisionId,
            fieldCode,
            newFieldValue

        FROM @Changes;


        --------------------------------------------------
        -- 16. Перевірка реконструйованих учасників
        --------------------------------------------------

        SELECT
            @SenderParticipantId = senderParticipantId,
            @ReceiverParticipantId = receiverParticipantId

        FROM dbo.vDealRevisionDetails

        WHERE revisionId = @NewRevisionId;


        IF @SenderParticipantId = @ReceiverParticipantId

            THROW 52124,
                N''Sender and receiver must be different participants.'',
                1;


        IF EXISTS
        (
            SELECT 1

            FROM @Changes AS c

            WHERE c.fieldCode IN (''Sender'', ''Receiver'')

              AND NOT EXISTS
              (
                  SELECT 1

                  FROM dbo.vDealParticipantDetails AS p

                  WHERE p.negotiationId = @NegotiationId

                    AND p.participantRoleCode =
                        c.fieldCode

                    AND p.participantId =
                        TRY_CONVERT(BIGINT, c.newFieldValue)

                    AND p.participantStatusCode IN
                    (
                        ''Active'',
                        ''Pending''
                    )
              )
        )

            THROW 52125,
                N''Invalid or unavailable delivery participant.'',
                1;


        --------------------------------------------------
        -- 17. Перевірка цілісності нової редакції
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND latestRevisionId = @NewRevisionId

              AND dealExecutionStatusCode = ''Draft''

              AND isActive = 1
              AND isLatestDeal = 1

              AND hasDealInconsistency = 0
        )

            THROW 52126,
                N''Created revision is inconsistent.'',
                1;


        COMMIT TRANSACTION;


        --------------------------------------------------
        -- 18. Повернення реконструйованих умов
        --------------------------------------------------

        SELECT *
        FROM dbo.vDealRevisionDetails
        WHERE revisionId = @NewRevisionId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.RejectInteractionContext';
EXEC sys.sp_executesql N'-- Процедура відхилення взаємодії
ALTER   PROCEDURE dbo.RejectInteractionContext
    @InteractionContextId BIGINT,
    @ResponderUserId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    /*
        Призначення:
            Відхилення односторонньої взаємодії
            власником цільового Order.

        Перехід:
            Unilateral -> Rejected

        Обмеження:
            - Поточний стан: Unilateral.
            - Дію виконує власник цільового Order.
            - Повторне відхилення заборонено.
            - Відхилення Mutual не підтримується
              цією процедурою.
    */

    IF @InteractionContextId IS NULL
       OR @ResponderUserId IS NULL
    BEGIN
        THROW 51042,
            N''InteractionContextId and ResponderUserId are required.'',
            1;
    END;

    UPDATE ic
    SET interactionStatusCode = ''Rejected''
    FROM dbo.InteractionContext AS ic
    WHERE ic.interactionContextId = @InteractionContextId
      AND ic.interactionStatusCode = ''Unilateral''
      AND
      (
          (
              ic.requestInitiatorCode = ''Deliverer''
              AND EXISTS
              (
                  SELECT 1
                  FROM dbo.DeliveryRequesterIntent AS r
                  WHERE r.deliveryRequesterIntentId =
                        ic.deliveryRequesterIntentId
                    AND r.authorDeliveryRequesterUserId =
                        @ResponderUserId
              )
          )
          OR
          (
              ic.requestInitiatorCode = ''DeliveryRequester''
              AND EXISTS
              (
                  SELECT 1
                  FROM dbo.DelivererIntent AS d
                  WHERE d.delivererIntentId =
                        ic.delivererIntentId
                    AND d.authorDelivererUserId =
                        @ResponderUserId
              )
          )
      );

    IF @@ROWCOUNT <> 1
    BEGIN
        THROW 51043,
            N''Interaction cannot be rejected: invalid state or responder.'',
            1;
    END;

    SELECT
        interactionContextId,
        interactionStatusCode
    FROM dbo.InteractionContext
    WHERE interactionContextId = @InteractionContextId;
END;';

SET @phase=N'dbo.RespondDealPhoneParticipant';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.RespondDealPhoneParticipant

    @PhoneParticipantId BIGINT,
    @VerifiedPhoneNumber NVARCHAR(4000),

    @Accept BIT,

    @FirstName NVARCHAR(4000) = NULL,
    @LastName NVARCHAR(4000) = NULL

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    --------------------------------------------------
    -- 1. Перевірка параметрів
    --------------------------------------------------

    IF @PhoneParticipantId IS NULL
       OR @VerifiedPhoneNumber IS NULL
       OR @Accept IS NULL

        THROW 52913,
            N''Invalid participant response parameters.'',
            1;


    IF DATALENGTH(@VerifiedPhoneNumber)
            NOT BETWEEN 6 AND 32

       OR DATALENGTH(@VerifiedPhoneNumber) <>
            LEN(@VerifiedPhoneNumber) * 2

       OR LEFT(@VerifiedPhoneNumber, 1) <> N''+''

       OR SUBSTRING(@VerifiedPhoneNumber, 2, 1)
            COLLATE Latin1_General_100_BIN2
            NOT LIKE N''[1-9]''

       OR SUBSTRING(@VerifiedPhoneNumber, 2, 4000)
            COLLATE Latin1_General_100_BIN2
            LIKE N''%[^0-9]%''

        THROW 52914,
            N''Invalid verified phone number.'',
            1;


    IF @Accept = 1

       AND
       (
           NULLIF(TRIM(@FirstName), N'''') IS NULL
           OR NULLIF(TRIM(@LastName), N'''') IS NULL

           OR DATALENGTH(TRIM(@FirstName)) > 400
           OR DATALENGTH(TRIM(@LastName)) > 400
       )

        THROW 52915,
            N''Valid first and last names are required.'',
            1;


    DECLARE @NowUtc DATETIME2(7);


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- 2. Перевірка актуальності запрошення
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.DealPhoneParticipant
                WITH (UPDLOCK, HOLDLOCK)

            WHERE phoneParticipantId =
                  @PhoneParticipantId

              AND phoneNumber =
                  @VerifiedPhoneNumber

              AND confirmedAtUtc IS NULL
              AND cancelledAtUtc IS NULL
        )

            THROW 52916,
                N''Phone invitation is unavailable or already processed.'',
                1;


        SET @NowUtc = SYSUTCDATETIME();


        --------------------------------------------------
        -- 3. Підтвердження участі
        --------------------------------------------------

        IF @Accept = 1
        BEGIN

            UPDATE dbo.DealPhoneParticipant

            SET
                firstName = TRIM(@FirstName),
                lastName = TRIM(@LastName),
                confirmedAtUtc = @NowUtc

            WHERE phoneParticipantId =
                  @PhoneParticipantId

              AND confirmedAtUtc IS NULL
              AND cancelledAtUtc IS NULL;


            IF @@ROWCOUNT <> 1

                THROW 52917,
                    N''Participant confirmation failed.'',
                    1;

        END


        --------------------------------------------------
        -- 4. Відхилення участі
        --------------------------------------------------

        ELSE
        BEGIN

            UPDATE dbo.DealPhoneParticipant

            SET cancelledAtUtc = @NowUtc

            WHERE phoneParticipantId =
                  @PhoneParticipantId

              AND confirmedAtUtc IS NULL
              AND cancelledAtUtc IS NULL;


            IF @@ROWCOUNT <> 1

                THROW 52918,
                    N''Participant rejection failed.'',
                    1;

        END;


        COMMIT TRANSACTION;


        SELECT *
        FROM dbo.vDealPhoneParticipantDetails
        WHERE phoneParticipantId = @PhoneParticipantId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.RespondTrustedConnectionRequest';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.RespondTrustedConnectionRequest

    @RequestId BIGINT,
    @ActorUserId BIGINT,
    @Accept BIT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    IF @RequestId IS NULL
       OR @ActorUserId IS NULL
       OR @Accept IS NULL

        THROW 52808,
            N''Invalid response parameters.'',
            1;


    DECLARE @SenderUserId BIGINT;
    DECLARE @ReceiverUserId BIGINT;


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- Визначення сторін запиту
        --------------------------------------------------

        SELECT
            @SenderUserId = senderUserId,
            @ReceiverUserId = receiverUserId

        FROM dbo.TrustedConnectionRequest

        WHERE requestId = @RequestId;


        IF @SenderUserId IS NULL
           OR @ReceiverUserId IS NULL

            THROW 52809,
                N''Trusted connection request not found.'',
                1;


        --------------------------------------------------
        -- Перевірка особи
        --------------------------------------------------

        IF @ActorUserId NOT IN
        (
            @SenderUserId,
            @ReceiverUserId
        )

            THROW 52810,
                N''Actor is not a request participant.'',
                1;


        IF @Accept = 1
           AND @ActorUserId <> @ReceiverUserId

            THROW 52811,
                N''Only the receiver may accept the request.'',
                1;


        --------------------------------------------------
        -- Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireTrustedConnectionPairLock

            @FirstUserId = @SenderUserId,
            @SecondUserId = @ReceiverUserId;


        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )

            THROW 52812,
                N''Actor account is unavailable.'',
                1;


        --------------------------------------------------
        -- Перевірка актуального стану запиту
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.TrustedConnectionRequest AS r
                WITH (UPDLOCK, HOLDLOCK)

            WHERE r.requestId = @RequestId

              AND r.rejectedByUserId IS NULL

              AND NOT EXISTS
              (
                  SELECT 1
                  FROM dbo.TrustedConnection AS c

                  WHERE c.causedRequestId = r.requestId
              )
        )

            THROW 52813,
                N''Request is no longer pending.'',
                1;


        --------------------------------------------------
        -- Прийняття
        --------------------------------------------------

        IF @Accept = 1
        BEGIN

            EXEC dbo.AssertTrustedConnectionUsersEligible

                @FirstUserId = @SenderUserId,
                @SecondUserId = @ReceiverUserId;


            IF EXISTS
            (
                SELECT 1

                FROM dbo.vTrustedConnectionDetails

                WHERE connectionCode = ''Active''

                AND
                (
                    (
                        initiatorUserId = @SenderUserId
                        AND receiverUserId = @ReceiverUserId
                    )

                    OR

                    (
                        initiatorUserId = @ReceiverUserId
                        AND receiverUserId = @SenderUserId
                    )
                )
            )

                THROW 52814,
                    N''Active trusted connection already exists.'',
                    1;


            INSERT INTO dbo.TrustedConnection
            (
                causedRequestId
            )
            VALUES
            (
                @RequestId
            );

        END


        --------------------------------------------------
        -- Відхилення
        --------------------------------------------------

        ELSE
        BEGIN

            UPDATE dbo.TrustedConnectionRequest

            SET rejectedByUserId = @ActorUserId

            WHERE requestId = @RequestId
              AND rejectedByUserId IS NULL;


            IF @@ROWCOUNT <> 1

                THROW 52815,
                    N''Request rejection failed.'',
                    1;

        END;


        COMMIT TRANSACTION;


        SELECT *
        FROM dbo.vTrustedConnectionDetails
        WHERE requestId = @RequestId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.SearchCompatibleOrders';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.SearchCompatibleOrders

    @ActorUserId BIGINT,
    @InitiatorRoleCode VARCHAR(64),
    @InitiatorOrderId BIGINT,

    @UseWeight BIT = 1,
    @UseLength BIT = 1,
    @UseDepth BIT = 1,
    @UseHeight BIT = 1,
    @UsePrice BIT = 1,
    @UseGeography BIT = 1,

    @MaxExtraDistanceMeters FLOAT = 25000,

    @DepartureFromUtc DATETIME2(7) = NULL,
    @DepartureToUtc DATETIME2(7) = NULL

AS
BEGIN

    SET NOCOUNT ON;


    --------------------------------------------------
    -- 1. Parameter validation
    --------------------------------------------------

    IF @ActorUserId IS NULL
       OR @InitiatorOrderId IS NULL
       OR @InitiatorRoleCode IS NULL

       OR @InitiatorRoleCode NOT IN
       (
           ''Deliverer'',
           ''DeliveryRequester''
       )

        THROW 53503,
            N''Invalid search parameters.'',
            1;


    IF @UseWeight IS NULL
       OR @UseLength IS NULL
       OR @UseDepth IS NULL
       OR @UseHeight IS NULL
       OR @UsePrice IS NULL
       OR @UseGeography IS NULL

        THROW 53504,
            N''Search flags cannot be NULL.'',
            1;


    IF @UseGeography = 1

       AND
       (
           @MaxExtraDistanceMeters IS NULL
           OR @MaxExtraDistanceMeters < 0
       )

        THROW 53505,
            N''Invalid maximum extra distance.'',
            1;


    IF @DepartureFromUtc > @DepartureToUtc

        THROW 53506,
            N''Invalid departure time interval.'',
            1;


    --------------------------------------------------
    -- 2. Initiator availability
    --------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1

        FROM dbo.vUserPublicProfile

        WHERE userId = @ActorUserId
          AND roleCode = @InitiatorRoleCode
          AND isAvailable = 1
    )

        THROW 53507,
            N''Initiator account or role is unavailable.'',
            1;


    --------------------------------------------------
    -- 3. Initiator order validation
    --------------------------------------------------

    IF @InitiatorRoleCode = ''Deliverer''

       AND NOT EXISTS
       (
           SELECT 1

           FROM dbo.vDelivererIntentDetails

           WHERE delivererIntentId =
                 @InitiatorOrderId

             AND authorDelivererUserId =
                 @ActorUserId

             AND isAvailableAsInitiator = 1
       )

        THROW 53508,
            N''Deliverer order is unavailable.'',
            1;


    IF @InitiatorRoleCode = ''DeliveryRequester''

       AND NOT EXISTS
       (
           SELECT 1

           FROM dbo.vDeliveryRequesterIntentDetails

           WHERE deliveryRequesterIntentId =
                 @InitiatorOrderId

             AND authorDeliveryRequesterUserId =
                 @ActorUserId

             AND isAvailableAsInitiator = 1
       )

        THROW 53509,
            N''Requester order is unavailable.'',
            1;


    --------------------------------------------------
    -- 4. Candidate selection
    --------------------------------------------------

    WITH CandidatePairs AS
    (
        SELECT

            d.delivererIntentId,

            d.authorDelivererUserId,

            r.deliveryRequesterIntentId,

            r.authorDeliveryRequesterUserId,

            r.deliveryRequesterShipmentId,

            -- Deliverer parameters

            d.startingCoordinates,
            d.endCoordinates,

            d.availableMaxWeight,
            d.availableMaxLength,
            d.availableMaxDepth,
            d.availableMaxHeight,

            d.minRewardReceived,
            d.maxRewardReceived,

            d.departureTimeAtUtc,

            -- Requester parameters

            r.receivingCoordinates,
            r.destinationCoordinates,

            r.minPriceWithoutCommission,
            r.maxPriceWithoutCommission,

            -- Shipment parameters

            r.shipmentName,
            r.shipmentDescription,

            r.shipmentWeight,
            r.shipmentLength,
            r.shipmentDepth,
            r.shipmentHeight


        FROM dbo.vDelivererIntentDetails AS d

        CROSS JOIN
            dbo.vDeliveryRequesterIntentDetails AS r


        JOIN dbo.vUserPublicProfile AS dp

            ON dp.userId =
               d.authorDelivererUserId

           AND dp.roleCode = ''Deliverer''

           AND dp.isAvailable = 1


        JOIN dbo.vUserPublicProfile AS rp

            ON rp.userId =
               r.authorDeliveryRequesterUserId

           AND rp.roleCode = ''DeliveryRequester''

           AND rp.isAvailable = 1


        WHERE

        --------------------------------------------------
        -- Search direction
        --------------------------------------------------

        (
            (
                @InitiatorRoleCode = ''Deliverer''

                AND d.delivererIntentId =
                    @InitiatorOrderId

                AND d.authorDelivererUserId =
                    @ActorUserId

                AND d.isAvailableAsInitiator = 1

                AND r.isAvailableAsTarget = 1
            )

            OR

            (
                @InitiatorRoleCode =
                    ''DeliveryRequester''

                AND r.deliveryRequesterIntentId =
                    @InitiatorOrderId

                AND r.authorDeliveryRequesterUserId =
                    @ActorUserId

                AND r.isAvailableAsInitiator = 1

                AND d.isAvailableAsTarget = 1
            )
        )


        --------------------------------------------------
        -- Self-interaction prevention
        --------------------------------------------------

        AND d.authorDelivererUserId <>
            r.authorDeliveryRequesterUserId


        --------------------------------------------------
        -- Weight
        --------------------------------------------------

        AND
        (
            @UseWeight = 0

            OR d.availableMaxWeight IS NULL

            OR r.shipmentWeight <=
               d.availableMaxWeight
        )


        --------------------------------------------------
        -- Length
        --------------------------------------------------

        AND
        (
            @UseLength = 0

            OR d.availableMaxLength IS NULL

            OR r.shipmentLength <=
               d.availableMaxLength
        )


        --------------------------------------------------
        -- Depth
        --------------------------------------------------

        AND
        (
            @UseDepth = 0

            OR d.availableMaxDepth IS NULL

            OR r.shipmentDepth <=
               d.availableMaxDepth
        )


        --------------------------------------------------
        -- Height
        --------------------------------------------------

        AND
        (
            @UseHeight = 0

            OR d.availableMaxHeight IS NULL

            OR r.shipmentHeight <=
               d.availableMaxHeight
        )


        --------------------------------------------------
        -- Price interval intersection
        --------------------------------------------------

        AND
        (
            @UsePrice = 0

            OR
            (
                (
                    d.minRewardReceived IS NULL

                    OR r.maxPriceWithoutCommission
                       IS NULL

                    OR d.minRewardReceived <=
                       r.maxPriceWithoutCommission
                )

                AND

                (
                    r.minPriceWithoutCommission
                       IS NULL

                    OR d.maxRewardReceived IS NULL

                    OR r.minPriceWithoutCommission <=
                       d.maxRewardReceived
                )
            )
        )


        --------------------------------------------------
        -- Optional departure time filters
        --------------------------------------------------

        AND
        (
            @DepartureFromUtc IS NULL

            OR d.departureTimeAtUtc >=
               @DepartureFromUtc
        )

        AND
        (
            @DepartureToUtc IS NULL

            OR d.departureTimeAtUtc <=
               @DepartureToUtc
        )
    ),


    --------------------------------------------------
    -- 5. Geographic distances
    --------------------------------------------------

    GeographicDistances AS
    (
        SELECT

            p.*,

            p.startingCoordinates.STDistance
            (
                p.endCoordinates
            ) AS directDistanceMeters,


            p.startingCoordinates.STDistance
            (
                p.receivingCoordinates
            ) AS distanceToPickupMeters,


            p.receivingCoordinates.STDistance
            (
                p.destinationCoordinates
            ) AS deliveryDistanceMeters,


            p.destinationCoordinates.STDistance
            (
                p.endCoordinates
            ) AS distanceFromDeliveryMeters

        FROM CandidatePairs AS p
    ),


    --------------------------------------------------
    -- 6. Estimated additional distance
    --------------------------------------------------

    GeographicEvaluation AS
    (
        SELECT

            g.*,

            (
                g.distanceToPickupMeters

                + g.deliveryDistanceMeters

                + g.distanceFromDeliveryMeters

            ) AS estimatedRouteDistanceMeters,


            CASE

                WHEN
                (
                    g.distanceToPickupMeters

                    + g.deliveryDistanceMeters

                    + g.distanceFromDeliveryMeters

                    - g.directDistanceMeters
                ) < 0

                    THEN CONVERT(FLOAT, 0)

                ELSE
                (
                    g.distanceToPickupMeters

                    + g.deliveryDistanceMeters

                    + g.distanceFromDeliveryMeters

                    - g.directDistanceMeters
                )

            END AS estimatedExtraDistanceMeters

        FROM GeographicDistances AS g
    )


    --------------------------------------------------
    -- 7. Final result
    --------------------------------------------------

    SELECT

        CASE

            WHEN @InitiatorRoleCode = ''Deliverer''

                THEN deliveryRequesterIntentId

            ELSE delivererIntentId

        END AS targetOrderId,


        CASE

            WHEN @InitiatorRoleCode = ''Deliverer''

                THEN authorDeliveryRequesterUserId

            ELSE authorDelivererUserId

        END AS targetUserId,


        CASE

            WHEN @InitiatorRoleCode = ''Deliverer''

                THEN ''DeliveryRequester''

            ELSE ''Deliverer''

        END AS targetRoleCode,


        g.*

    FROM GeographicEvaluation AS g

    WHERE

        @UseGeography = 0

        OR
        (
            estimatedExtraDistanceMeters IS NOT NULL

            AND estimatedExtraDistanceMeters <=
                @MaxExtraDistanceMeters
        )


    ORDER BY

        CASE

            WHEN estimatedExtraDistanceMeters IS NULL

            THEN 1 ELSE 0

        END,

        estimatedExtraDistanceMeters,

        delivererIntentId,

        deliveryRequesterIntentId

    OPTION (RECOMPILE);

END;';

SET @phase=N'dbo.SelectDealPaymentMethod';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.SelectDealPaymentMethod

    @NegotiationId BIGINT,
    @ActorUserId BIGINT,
    @PaymentMethodId BIGINT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @NegotiationId IS NULL
       OR @ActorUserId IS NULL
       OR @PaymentMethodId IS NULL

        THROW 52403,
            N''Invalid payment method selection parameters.'',
            1;

    DECLARE @InteractionContextId BIGINT;
    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;

    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @SelectionId BIGINT;

    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 1. Визначення контексту взаємодії
        --------------------------------------------------

        SELECT
            @InteractionContextId = interactionContextId

        FROM dbo.DealNegotiation

        WHERE negotiationId = @NegotiationId;

        IF @InteractionContextId IS NULL

            THROW 52404,
                N''Negotiation not found.'',
                1;


        --------------------------------------------------
        -- 2. Конкурентне блокування
        --------------------------------------------------

        EXEC dbo.AcquireInteractionIntentLocks

            @InteractionContextId =
                @InteractionContextId,

            @DelivererIntentId =
                @DId OUTPUT,

            @DeliveryRequesterIntentId =
                @RId OUTPUT,

            @RequestInitiatorCode =
                @InitiatorCode OUTPUT,

            @InteractionStatusCode =
                @InteractionStatus OUTPUT;


        IF @InteractionStatus IS NULL
           OR @InteractionStatus <> ''Mutual''

            THROW 52405,
                N''Interaction must be Mutual.'',
                1;


        --------------------------------------------------
        -- 3. Перевірка допустимості вибору
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.vCollaborativeDealDetails

            WHERE negotiationId = @NegotiationId

              AND isAgreed = 1
              AND isActive = 1
              AND isLatestDeal = 1

              AND isExecutionBlocked = 0
              AND isAuthorizationSucceeded = 0

              AND dealExecutionStatusCode IN
              (
                  ''AwaitingPaymentMethodSelection'',
                  ''AwaitingPaymentAuthorization''
              )

              AND @ActorUserId IN
              (
                  authorDelivererUserId,
                  authorDeliveryRequesterUserId
              )
        )

            THROW 52406,
                N''Payment method selection is not allowed.'',
                1;


        --------------------------------------------------
        -- 4. Перевірка акаунта
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )

            THROW 52407,
                N''User account is unavailable.'',
                1;


        --------------------------------------------------
        -- 5. Належність та доступність платіжного методу
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.UserPaymentMethod
                WITH (UPDLOCK, HOLDLOCK)

            WHERE paymentMethodId = @PaymentMethodId
              AND userId = @ActorUserId
              AND disabledAtUtc IS NULL
        )

            THROW 52408,
                N''Payment method is unavailable or belongs to another user.'',
                1;


        --------------------------------------------------
        -- 6. Ідемпотентність повторного вибору
        --------------------------------------------------

        SELECT
            @SelectionId = choicedPaymentMethodId

        FROM dbo.vDealSelectedPaymentMethod

        WHERE negotiationId = @NegotiationId
          AND userId = @ActorUserId
          AND paymentMethodId = @PaymentMethodId
          AND isPaymentActive = 1;


        --------------------------------------------------
        -- 7. Фіксація нового вибору
        --------------------------------------------------

        IF @SelectionId IS NULL
        BEGIN

            INSERT INTO dbo.SelectedPaymentMethod
            (
                negotiationId,
                paymentMethodId
            )
            VALUES
            (
                @NegotiationId,
                @PaymentMethodId
            );

            SET @SelectionId =
                CONVERT(BIGINT, SCOPE_IDENTITY());

        END;


        COMMIT TRANSACTION;


        SELECT
            @SelectionId AS choicedPaymentMethodId,
            @NegotiationId AS negotiationId,
            @PaymentMethodId AS paymentMethodId,
            @ActorUserId AS userId;

    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.SendUserMessage';
EXEC sys.sp_executesql N'
    ALTER PROCEDURE dbo.SendUserMessage
        @InteractionContextId BIGINT,
        @AuthorUserId BIGINT,
        @MessageText NVARCHAR(MAX)
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;


        --------------------------------------------------
        -- 1. Валідація параметрів
        --------------------------------------------------

        IF @InteractionContextId IS NULL
           OR @AuthorUserId IS NULL
           OR @MessageText IS NULL

            THROW 51040,
                N''Invalid message parameters.'',
                1;


        --------------------------------------------------
        -- 2. Локальні змінні
        --------------------------------------------------

        DECLARE
            @InteractionStatusCode VARCHAR(64),
            @InteractionStartAtUtc DATETIME2(7),

            @DelivererIntentId BIGINT,
            @DeliveryRequesterIntentId BIGINT,

            @DelivererUserId BIGINT,
            @DeliveryRequesterUserId BIGINT,

            @LatestAgreedNegotiationId BIGINT,

            @MaxNumberMessages INT,
            @PolicyFound BIT = 0,

            @MessageCount BIGINT,
            @NewMessageId BIGINT;


        BEGIN TRY
            BEGIN TRANSACTION;


            --------------------------------------------------
            -- 3. Отримання та блокування взаємодії
            --------------------------------------------------

            SELECT
                @InteractionStatusCode =
                    ic.interactionStatusCode,

                @InteractionStartAtUtc =
                    ic.interactionStartAtUtc,

                @DelivererIntentId =
                    ic.delivererIntentId,

                @DeliveryRequesterIntentId =
                    ic.deliveryRequesterIntentId,

                @DelivererUserId =
                    d.authorDelivererUserId,

                @DeliveryRequesterUserId =
                    r.authorDeliveryRequesterUserId

            FROM dbo.InteractionContext AS ic
                WITH (UPDLOCK, HOLDLOCK)

            INNER JOIN dbo.DelivererIntent AS d
                ON d.delivererIntentId =
                   ic.delivererIntentId

            INNER JOIN dbo.DeliveryRequesterIntent AS r
                ON r.deliveryRequesterIntentId =
                   ic.deliveryRequesterIntentId

            WHERE ic.interactionContextId =
                @InteractionContextId;


            IF @InteractionStatusCode IS NULL

                THROW 51041,
                    N''Interaction context not found.'',
                    1;


            --------------------------------------------------

            -- 4. Отримання останньої укладеної угоди
            --------------------------------------------------

            SELECT TOP (1)
                @LatestAgreedNegotiationId = cd.negotiationId

            FROM dbo.vCollaborativeDealDetails AS cd

            WHERE cd.interactionContextId =
                  @InteractionContextId

              AND cd.agreedAtUtc IS NOT NULL

            ORDER BY
                cd.createdAtUtc DESC,
                cd.negotiationId DESC;


            --------------------------------------------------
            -- 5. Перевірка належності до чату
            --------------------------------------------------

            IF @AuthorUserId <> @DelivererUserId

               AND @AuthorUserId <>
                   @DeliveryRequesterUserId

               AND NOT EXISTS
               (
                   SELECT 1

                   FROM dbo.vInteractionParticipant AS p

                   WHERE p.interactionContextId =
                         @InteractionContextId

                     AND p.negotiationId =
                         @LatestAgreedNegotiationId

                     AND p.userId = @AuthorUserId

                     AND p.interactionParticipantRoleCode =
                         ''ThirdParty''

                     AND p.participantStatusCode =
                         ''Active''
               )

                THROW 51042,
                    N''User is not a participant of this chat.'',
                    1;


            --------------------------------------------------
            -- 7. Перевірка архівності взаємодії
            --
            -- Fulfilled в іншій взаємодії
            -- блокує надсилання повідомлень.
            --------------------------------------------------

            IF EXISTS
            (
                SELECT 1

                FROM dbo.InteractionContext AS related

                INNER JOIN dbo.vCollaborativeDealDetails AS cd
                    WITH (HOLDLOCK)

                    ON cd.interactionContextId =
                       related.interactionContextId

                WHERE related.interactionContextId <>
                        @InteractionContextId

                  AND
                  (
                      related.delivererIntentId =
                          @DelivererIntentId

                      OR

                      related.deliveryRequesterIntentId =
                          @DeliveryRequesterIntentId
                  )

                  AND cd.dealExecutionStatusCode =
                      ''Fulfilled''
            )

                THROW 51045,
                    N''Cannot send messages to an archived interaction.'',
                    1;


            --------------------------------------------------
            -- 8. Отримання історичної політики чату
            --------------------------------------------------

            SELECT
                @MaxNumberMessages =
                    p.maxNumberMessages,

                @PolicyFound = 1

            FROM dbo.ChatAccessPolicy
                FOR SYSTEM_TIME ALL AS p

            WHERE p.interactionStatusCode =
                    @InteractionStatusCode

              AND @InteractionStartAtUtc >= p.validFrom
              AND @InteractionStartAtUtc < p.validTo;


            IF @PolicyFound = 0

                THROW 51043,
                    N''Chat access policy not found.'',
                    1;


            --------------------------------------------------
            -- 9. Перевірка ліміту повідомлень
            --------------------------------------------------

            IF @MaxNumberMessages IS NOT NULL
            BEGIN

                SELECT
                    @MessageCount = COUNT_BIG(*)

                FROM dbo.UserMessage

                WHERE interactionContextId =
                    @InteractionContextId;


                IF @MessageCount >= @MaxNumberMessages

                    THROW 51044,
                        N''Chat message limit exceeded.'',
                        1;

            END;


            --------------------------------------------------
            -- 10. Створення повідомлення
            --------------------------------------------------

            INSERT INTO dbo.UserMessage
            (
                userMessageText,
                interactionContextId,
                authorUserId
            )
            VALUES
            (
                @MessageText,
                @InteractionContextId,
                @AuthorUserId
            );


            SET @NewMessageId =
                CAST(SCOPE_IDENTITY() AS BIGINT);


            --------------------------------------------------
            -- 11. Завершення операції
            --------------------------------------------------

            COMMIT TRANSACTION;

            SELECT
                @NewMessageId
                    AS userMessageId,

                @InteractionContextId
                    AS interactionContextId,

                @AuthorUserId
                    AS authorUserId;

        END TRY
        BEGIN CATCH

            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            THROW;

        END CATCH;
    END;';

SET @phase=N'dbo.SetDelivererOrderStatus';
EXEC sys.sp_executesql N'

    ALTER PROCEDURE dbo.SetDelivererOrderStatus
        @OrderId BIGINT,
        @ActorUserId BIGINT,
        @NewStatusCode VARCHAR(64)
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;

        --------------------------------------------------
        -- Валідація параметрів
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @ActorUserId IS NULL
           OR @NewStatusCode IS NULL
            THROW 51620,
                N''Invalid Order status parameters.'',
                1;

        IF @NewStatusCode NOT IN
        (
            ''Draft'',
            ''Private'',
            ''Published'',
            ''Cancelled''
        )
            THROW 51621,
                N''Invalid target Order status.'',
                1;

        DECLARE @CurrentStatus VARCHAR(64);
        DECLARE @CanonicalStatus VARCHAR(64);
        DECLARE @OwnerUserId BIGINT;
        DECLARE @WasChanged BIT = 0;
        DECLARE @LockResult INT;

        DECLARE @LockResource NVARCHAR(255) =
            CONCAT(
                N''PassBy:Intent:D:'',
                CONVERT(NVARCHAR(20), @OrderId)
            );

        BEGIN TRY
            BEGIN TRANSACTION;

            --------------------------------------------------
            -- Конкурентне блокування Order
            --------------------------------------------------

            EXEC @LockResult = sys.sp_getapplock
                @Resource = @LockResource,
                @LockMode = ''Exclusive'',
                @LockOwner = ''Transaction'',
                @DbPrincipal = ''public'',
                @LockTimeout = 10000;

            IF @LockResult < 0
                THROW 51622,
                    N''Failed to lock Order.'',
                    1;

            --------------------------------------------------
            -- Отримання актуального стану
            --------------------------------------------------

            SELECT
                @CurrentStatus = orderStatusCode,
                @OwnerUserId = authorDelivererUserId
            FROM dbo.DelivererIntent
                WITH (UPDLOCK, HOLDLOCK)
            WHERE delivererIntentId = @OrderId;

            IF @OwnerUserId IS NULL
                THROW 51623,
                    N''Order not found.'',
                    1;

            IF @OwnerUserId <> @ActorUserId
                THROW 51624,
                    N''Actor does not own this Order.'',
                    1;

            SELECT
                @CanonicalStatus = orderStatusCode
            FROM dbo.OrderStatus
            WHERE orderStatusCode = @NewStatusCode;

            IF @CanonicalStatus IS NULL
                THROW 51621,
                    N''Invalid target Order status.'',
                    1;

            SET @NewStatusCode = @CanonicalStatus;

            --------------------------------------------------
            -- Ідемпотентність
            --
            -- Повторний запит не виконує UPDATE.
            --------------------------------------------------

            IF @CurrentStatus = @NewStatusCode
            BEGIN
                COMMIT TRANSACTION;

                SELECT
                    @OrderId AS delivererIntentId,
                    @CurrentStatus AS previousOrderStatusCode,
                    @CurrentStatus AS orderStatusCode,
                    @WasChanged AS wasChanged;

                RETURN;
            END;

            --------------------------------------------------
            -- Захист фінальних станів
            --------------------------------------------------

            IF @CurrentStatus = ''Cancelled''
                THROW 51625,
                    N''Cancelled Order is immutable.'',
                    1;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.InteractionContext AS ic
                INNER JOIN dbo.vCollaborativeDealDetails AS cd
                    ON cd.interactionContextId =
                       ic.interactionContextId
                WHERE ic.delivererIntentId = @OrderId
                  AND cd.dealExecutionStatusCode =
                      ''Fulfilled''
            )
                THROW 51626,
                    N''Fulfilled Order is immutable.'',
                    1;

            --------------------------------------------------
            -- Перевірка допустимості переходу
            --------------------------------------------------

            IF NOT
            (
                (
                    @CurrentStatus = ''Draft''
                    AND @NewStatusCode IN
                    (
                        ''Private'',
                        ''Published'',
                        ''Cancelled''
                    )
                )
                OR
                (
                    @CurrentStatus = ''Private''
                    AND @NewStatusCode IN
                    (
                        ''Published'',
                        ''Cancelled''
                    )
                )
                OR
                (
                    @CurrentStatus = ''Published''
                    AND @NewStatusCode IN
                    (
                        ''Private'',
                        ''Cancelled''
                    )
                )
            )
                THROW 51627,
                    N''Invalid Order status transition.'',
                    1;

            --------------------------------------------------
            -- Додаткові перевірки при скасуванні
            --------------------------------------------------

            IF @NewStatusCode = ''Cancelled''
            BEGIN

                -- Активна угода резервує Order.

                IF EXISTS
                (
                    SELECT 1
                    FROM dbo.InteractionContext AS ic
                    INNER JOIN dbo.vCollaborativeDealDetails AS cd
                        ON cd.interactionContextId =
                           ic.interactionContextId
                    WHERE ic.delivererIntentId = @OrderId
                      AND cd.isActive = 1
                )
                    THROW 51628,
                        N''Order has an active deal.'',
                        1;

                -- Активні неархівні взаємодії.

                IF EXISTS
                (
                    SELECT 1
                    FROM dbo.vInteractionContextDetails AS ic
                    WHERE ic.delivererIntentId = @OrderId
                      AND ic.interactionStatusCode IN
                          (''Unilateral'', ''Mutual'')
                      AND ic.isArchived = 0
                )
                    THROW 51629,
                        N''Order has an active interaction.'',
                        1;

            END;

            --------------------------------------------------
            -- Атомарна зміна статусу
            --------------------------------------------------

            UPDATE dbo.DelivererIntent
            SET orderStatusCode = @NewStatusCode
            WHERE delivererIntentId = @OrderId
              AND orderStatusCode = @CurrentStatus;

            IF @@ROWCOUNT <> 1
                THROW 51630,
                    N''Order status update failed.'',
                    1;

            SET @WasChanged = 1;

            COMMIT TRANSACTION;

            SELECT
                @OrderId AS delivererIntentId,
                @CurrentStatus AS previousOrderStatusCode,
                @NewStatusCode AS orderStatusCode,
                @WasChanged AS wasChanged;

        END TRY
        BEGIN CATCH

            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            THROW;

        END CATCH;
    END;';

SET @phase=N'dbo.SetDeliveryRequesterOrderStatus';
EXEC sys.sp_executesql N'

    ALTER PROCEDURE dbo.SetDeliveryRequesterOrderStatus
        @OrderId BIGINT,
        @ActorUserId BIGINT,
        @NewStatusCode VARCHAR(64)
    AS
    BEGIN
        SET NOCOUNT ON;
        SET XACT_ABORT ON;

        --------------------------------------------------
        -- Валідація параметрів
        --------------------------------------------------

        IF @OrderId IS NULL
           OR @ActorUserId IS NULL
           OR @NewStatusCode IS NULL
            THROW 51620,
                N''Invalid Order status parameters.'',
                1;

        IF @NewStatusCode NOT IN
        (
            ''Draft'',
            ''Private'',
            ''Published'',
            ''Cancelled''
        )
            THROW 51621,
                N''Invalid target Order status.'',
                1;

        DECLARE @CurrentStatus VARCHAR(64);
        DECLARE @CanonicalStatus VARCHAR(64);
        DECLARE @OwnerUserId BIGINT;
        DECLARE @WasChanged BIT = 0;
        DECLARE @LockResult INT;

        DECLARE @LockResource NVARCHAR(255) =
            CONCAT(
                N''PassBy:Intent:R:'',
                CONVERT(NVARCHAR(20), @OrderId)
            );

        BEGIN TRY
            BEGIN TRANSACTION;

            --------------------------------------------------
            -- Конкурентне блокування Order
            --------------------------------------------------

            EXEC @LockResult = sys.sp_getapplock
                @Resource = @LockResource,
                @LockMode = ''Exclusive'',
                @LockOwner = ''Transaction'',
                @DbPrincipal = ''public'',
                @LockTimeout = 10000;

            IF @LockResult < 0
                THROW 51622,
                    N''Failed to lock Order.'',
                    1;

            --------------------------------------------------
            -- Отримання актуального стану
            --------------------------------------------------

            SELECT
                @CurrentStatus = orderStatusCode,
                @OwnerUserId = authorDeliveryRequesterUserId
            FROM dbo.DeliveryRequesterIntent
                WITH (UPDLOCK, HOLDLOCK)
            WHERE deliveryRequesterIntentId = @OrderId;

            IF @OwnerUserId IS NULL
                THROW 51623,
                    N''Order not found.'',
                    1;

            IF @OwnerUserId <> @ActorUserId
                THROW 51624,
                    N''Actor does not own this Order.'',
                    1;

            SELECT
                @CanonicalStatus = orderStatusCode
            FROM dbo.OrderStatus
            WHERE orderStatusCode = @NewStatusCode;

            IF @CanonicalStatus IS NULL
                THROW 51621,
                    N''Invalid target Order status.'',
                    1;

            SET @NewStatusCode = @CanonicalStatus;

            --------------------------------------------------
            -- Ідемпотентність
            --
            -- Повторний запит не виконує UPDATE.
            --------------------------------------------------

            IF @CurrentStatus = @NewStatusCode
            BEGIN
                COMMIT TRANSACTION;

                SELECT
                    @OrderId AS deliveryRequesterIntentId,
                    @CurrentStatus AS previousOrderStatusCode,
                    @CurrentStatus AS orderStatusCode,
                    @WasChanged AS wasChanged;

                RETURN;
            END;

            --------------------------------------------------
            -- Захист фінальних станів
            --------------------------------------------------

            IF @CurrentStatus = ''Cancelled''
                THROW 51625,
                    N''Cancelled Order is immutable.'',
                    1;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.InteractionContext AS ic
                INNER JOIN dbo.vCollaborativeDealDetails AS cd
                    ON cd.interactionContextId =
                       ic.interactionContextId
                WHERE ic.deliveryRequesterIntentId = @OrderId
                  AND cd.dealExecutionStatusCode =
                      ''Fulfilled''
            )
                THROW 51626,
                    N''Fulfilled Order is immutable.'',
                    1;

            --------------------------------------------------
            -- Перевірка допустимості переходу
            --------------------------------------------------

            IF NOT
            (
                (
                    @CurrentStatus = ''Draft''
                    AND @NewStatusCode IN
                    (
                        ''Private'',
                        ''Published'',
                        ''Cancelled''
                    )
                )
                OR
                (
                    @CurrentStatus = ''Private''
                    AND @NewStatusCode IN
                    (
                        ''Published'',
                        ''Cancelled''
                    )
                )
                OR
                (
                    @CurrentStatus = ''Published''
                    AND @NewStatusCode IN
                    (
                        ''Private'',
                        ''Cancelled''
                    )
                )
            )
                THROW 51627,
                    N''Invalid Order status transition.'',
                    1;

            --------------------------------------------------
            -- Додаткові перевірки при скасуванні
            --------------------------------------------------

            IF @NewStatusCode = ''Cancelled''
            BEGIN

                -- Активна угода резервує Order.

                IF EXISTS
                (
                    SELECT 1
                    FROM dbo.InteractionContext AS ic
                    INNER JOIN dbo.vCollaborativeDealDetails AS cd
                        ON cd.interactionContextId =
                           ic.interactionContextId
                    WHERE ic.deliveryRequesterIntentId = @OrderId
                      AND cd.isActive = 1
                )
                    THROW 51628,
                        N''Order has an active deal.'',
                        1;

                -- Активні неархівні взаємодії.

                IF EXISTS
                (
                    SELECT 1
                    FROM dbo.vInteractionContextDetails AS ic
                    WHERE ic.deliveryRequesterIntentId = @OrderId
                      AND ic.interactionStatusCode IN
                          (''Unilateral'', ''Mutual'')
                      AND ic.isArchived = 0
                )
                    THROW 51629,
                        N''Order has an active interaction.'',
                        1;

            END;

            --------------------------------------------------
            -- Атомарна зміна статусу
            --------------------------------------------------

            UPDATE dbo.DeliveryRequesterIntent
            SET orderStatusCode = @NewStatusCode
            WHERE deliveryRequesterIntentId = @OrderId
              AND orderStatusCode = @CurrentStatus;

            IF @@ROWCOUNT <> 1
                THROW 51630,
                    N''Order status update failed.'',
                    1;

            SET @WasChanged = 1;

            COMMIT TRANSACTION;

            SELECT
                @OrderId AS deliveryRequesterIntentId,
                @CurrentStatus AS previousOrderStatusCode,
                @NewStatusCode AS orderStatusCode,
                @WasChanged AS wasChanged;

        END TRY
        BEGIN CATCH

            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            THROW;

        END CATCH;
    END;';

SET @phase=N'dbo.TerminateTrustedConnection';
EXEC sys.sp_executesql N'
CREATE   PROCEDURE dbo.TerminateTrustedConnection

    @ConnectionId BIGINT,
    @ActorUserId BIGINT

AS
BEGIN

    SET NOCOUNT ON;
    SET XACT_ABORT ON;


    IF @ConnectionId IS NULL
       OR @ActorUserId IS NULL

        THROW 52816,
            N''Invalid termination parameters.'',
            1;


    DECLARE @SenderUserId BIGINT;
    DECLARE @ReceiverUserId BIGINT;


    BEGIN TRY
        BEGIN TRANSACTION;


        --------------------------------------------------
        -- Визначення сторін зв''язку
        --------------------------------------------------

        SELECT
            @SenderUserId = senderUserId,
            @ReceiverUserId = receiverUserId

        FROM dbo.TrustedConnectionRequest

        WHERE requestId = @ConnectionId;


        IF @SenderUserId IS NULL
           OR @ReceiverUserId IS NULL

            THROW 52817,
                N''Trusted connection not found.'',
                1;


        IF @ActorUserId NOT IN
        (
            @SenderUserId,
            @ReceiverUserId
        )

            THROW 52818,
                N''Actor does not participate in the connection.'',
                1;


        EXEC dbo.AcquireTrustedConnectionPairLock

            @FirstUserId = @SenderUserId,
            @SecondUserId = @ReceiverUserId;


        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.UserAccount WITH (HOLDLOCK)

            WHERE userId = @ActorUserId
              AND isBlocked = 0
        )

            THROW 52819,
                N''Actor account is unavailable.'',
                1;


        --------------------------------------------------
        -- Блокування активного довіреного зв''язку
        --------------------------------------------------

        IF NOT EXISTS
        (
            SELECT 1

            FROM dbo.TrustedConnection
                WITH (UPDLOCK, HOLDLOCK)

            WHERE causedRequestId = @ConnectionId

              AND terminatedAtUtc IS NULL
              AND terminatedByUserId IS NULL
        )

            THROW 52820,
                N''Trusted connection is not active.'',
                1;


        --------------------------------------------------
        -- Захист укладених активних угод
        --
        -- Завершені угоди не перешкоджають припиненню.
        -- У Draft замовник може змінити учасника.
        --------------------------------------------------

        IF EXISTS
        (
            SELECT 1

            FROM dbo.CollaborativeDeal AS cd

            JOIN dbo.DealParticipant AS p

                ON p.participantId IN
                (
                    cd.senderParticipantId,
                    cd.receiverParticipantId
                )

            JOIN dbo.vCollaborativeDealDetails AS d

                ON d.negotiationId =
                   cd.negotiationId

            WHERE p.trustedConnectionId =
                  @ConnectionId

              AND d.isActive = 1
        )

            THROW 52821,
                N''Connection is used by an active agreed deal.'',
                1;


        --------------------------------------------------
        -- Фіксація припинення
        --------------------------------------------------

        UPDATE dbo.TrustedConnection

        SET
            terminatedAtUtc = SYSUTCDATETIME(),
            terminatedByUserId = @ActorUserId

        WHERE causedRequestId = @ConnectionId
          AND terminatedAtUtc IS NULL;


        IF @@ROWCOUNT <> 1

            THROW 52822,
                N''Trusted connection termination failed.'',
                1;


        COMMIT TRANSACTION;


        SELECT *
        FROM dbo.vTrustedConnectionDetails
        WHERE connectionId = @ConnectionId;


    END TRY
    BEGIN CATCH

        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;

    END CATCH;

END;';

SET @phase=N'dbo.TR_CollaborativeDeal_ActiveTrustedConnections';
EXEC sys.sp_executesql N'
CREATE   TRIGGER dbo.TR_CollaborativeDeal_ActiveTrustedConnections

ON dbo.CollaborativeDeal

AFTER INSERT

AS
BEGIN

    SET NOCOUNT ON;

    DECLARE @TerminatedConnectionCount BIGINT;


    --------------------------------------------------
    -- Блокування використаних довірених зв''язків
    -- до завершення транзакції укладання угоди.
    --------------------------------------------------

    SELECT
        @TerminatedConnectionCount = COUNT_BIG
        (
            CASE
                WHEN c.terminatedAtUtc IS NOT NULL
                THEN 1
            END
        )

    FROM inserted AS i

    JOIN dbo.DealParticipant AS p

        ON p.participantId IN
        (
            i.senderParticipantId,
            i.receiverParticipantId
        )

    JOIN dbo.TrustedConnection AS c
        WITH (UPDLOCK, HOLDLOCK)

        ON c.causedRequestId =
           p.trustedConnectionId;


    IF @TerminatedConnectionCount > 0

        THROW 52823,
            N''An agreed deal cannot use a terminated trusted connection.'',
            1;

END;';

SET @phase=N'dbo.TR_CollaborativeDeal_RequesterParticipant';
EXEC sys.sp_executesql N'
CREATE   TRIGGER dbo.TR_CollaborativeDeal_RequesterParticipant

ON dbo.CollaborativeDeal

AFTER INSERT, UPDATE

AS
BEGIN

    SET NOCOUNT ON;


    IF EXISTS
    (
        SELECT 1

        FROM inserted AS d

        JOIN dbo.DealNegotiation AS n

            ON n.negotiationId = d.negotiationId

        JOIN dbo.InteractionContext AS i

            ON i.interactionContextId =
               n.interactionContextId

        JOIN dbo.DeliveryRequesterIntent AS ri

            ON ri.deliveryRequesterIntentId =
               i.deliveryRequesterIntentId

        JOIN dbo.DealParticipant AS sender

            ON sender.participantId =
               d.senderParticipantId

        JOIN dbo.DealParticipant AS receiver

            ON receiver.participantId =
               d.receiverParticipantId

        WHERE
        (
            CASE

                WHEN sender.deliveryRequesterUserId =
                     ri.authorDeliveryRequesterUserId

                THEN 1 ELSE 0

            END

            +

            CASE

                WHEN receiver.deliveryRequesterUserId =
                     ri.authorDeliveryRequesterUserId

                THEN 1 ELSE 0

            END
        ) <> 1

        OR
        (
            sender.deliveryRequesterUserId IS NOT NULL

            AND sender.deliveryRequesterUserId <>
                ri.authorDeliveryRequesterUserId
        )

        OR
        (
            receiver.deliveryRequesterUserId IS NOT NULL

            AND receiver.deliveryRequesterUserId <>
                ri.authorDeliveryRequesterUserId
        )
    )

        THROW 52919,
            N''Exactly one delivery participant must be the requester.'',
            1;

END;';

SET @phase=N'dbo.TR_DelivererIntent_ImmutableFinalStates';
EXEC sys.sp_executesql N'
ALTER   TRIGGER dbo.TR_DelivererIntent_ImmutableFinalStates
ON dbo.DelivererIntent
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Заборона фізичного видалення.

    IF EXISTS
    (
        SELECT 1
        FROM deleted AS d
        LEFT JOIN inserted AS i
            ON i.delivererIntentId = d.delivererIntentId
        WHERE i.delivererIntentId IS NULL
    )
        THROW 51602,
            N''DelivererIntent cannot be deleted.'',
            1;

    -- Незмінність скасованого Order.

    IF EXISTS
    (
        SELECT 1
        FROM deleted
        WHERE orderStatusCode = ''Cancelled''
    )
        THROW 51603,
            N''Cancelled DelivererIntent is immutable.'',
            1;

    -- Незмінність успішно виконаного Order.

    IF EXISTS
    (
        SELECT 1
        FROM deleted AS d

        INNER JOIN dbo.vCollaborativeDealDetails AS cd
            WITH (READCOMMITTEDLOCK)
            ON cd.delivererIntentId = d.delivererIntentId

        WHERE cd.dealExecutionStatusCode = ''Fulfilled''
    )
        THROW 51160,
            N''DelivererIntent: fulfilled Order is immutable.'',
            1;
END;';

SET @phase=N'dbo.TR_DeliveryRequesterIntent_ImmutableFinalStates';
EXEC sys.sp_executesql N'
ALTER   TRIGGER dbo.TR_DeliveryRequesterIntent_ImmutableFinalStates
ON dbo.DeliveryRequesterIntent
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Заборона фізичного видалення.

    IF EXISTS
    (
        SELECT 1
        FROM deleted AS d
        LEFT JOIN inserted AS i
            ON i.deliveryRequesterIntentId =
               d.deliveryRequesterIntentId
        WHERE i.deliveryRequesterIntentId IS NULL
    )
        THROW 51604,
            N''DeliveryRequesterIntent cannot be deleted.'',
            1;

    -- Незмінність скасованого Order.

    IF EXISTS
    (
        SELECT 1
        FROM deleted
        WHERE orderStatusCode = ''Cancelled''
    )
        THROW 51605,
            N''Cancelled DeliveryRequesterIntent is immutable.'',
            1;

    -- Незмінність успішно виконаного Order.

    IF EXISTS
    (
        SELECT 1
        FROM deleted AS d

        INNER JOIN dbo.vCollaborativeDealDetails AS cd
            WITH (READCOMMITTEDLOCK)
            ON cd.deliveryRequesterIntentId =
               d.deliveryRequesterIntentId

        WHERE cd.dealExecutionStatusCode = ''Fulfilled''
    )
        THROW 51161,
            N''DeliveryRequesterIntent: fulfilled Order is immutable.'',
            1;
END;';

SET @phase=N'dbo.TR_PricingPolicy_BlockInsertDelete';
EXEC sys.sp_executesql N'
-- Глобальна структурна заборона на додавання налаштувань системи з ціноутворення
ALTER   TRIGGER dbo.TR_PricingPolicy_BlockInsertDelete
ON dbo.PricingPolicy
AFTER INSERT, DELETE
AS
/*
    Заборона створення та видалення записів.

    AFTER-тригер відхиляє INSERT і DELETE.
    UPDATE залишається дозволеним.
*/
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted)
       OR EXISTS (SELECT 1 FROM deleted)
    BEGIN;
        THROW 51001,
            N''PricingPolicy: INSERT and DELETE are prohibited.'',
            1;
    END;
END;';

SET @phase=N'dbo.TR_UserAccount_CreateUserSettings';
EXEC sys.sp_executesql N'
        ALTER   TRIGGER
            dbo.TR_UserAccount_CreateUserSettings
        ON dbo.UserAccount
        AFTER INSERT
        AS
        BEGIN
            SET NOCOUNT ON;

            -- Новий акаунт не може одразу мати підтверджений телефон.
            IF EXISTS (SELECT 1 FROM inserted WHERE phoneConfirmedAtUtc IS NOT NULL)
                THROW 52709, N''New account cannot have a confirmed phone.'', 1;

            INSERT INTO dbo.UserSettings
            (
                userId
            )
            SELECT
                i.userId
            FROM inserted AS i;
        END;';

-- Політика passby_backend з кінцевого каталогу. Права інших користувачів не перепризначаються.
SET @phase=N'Права passby_backend';
EXEC sys.sp_executesql N'DENY DELETE ON SCHEMA::[dbo] TO [passby_backend];
GRANT INSERT, SELECT, UPDATE ON SCHEMA::[dbo] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[AcceptCollaborativeDeal] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[AcceptInteractionContext] TO [passby_backend];
DENY EXECUTE ON OBJECT::[dbo].[AcquireInteractionIntentLocks] TO [passby_backend];
DENY EXECUTE ON OBJECT::[dbo].[AcquireTrustedConnectionPairLock] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[AllowedProposedRole] TO [passby_backend];
DENY EXECUTE ON OBJECT::[dbo].[AssertTrustedConnectionUsersEligible] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[AttemptStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[ChatAccessPolicy] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[ChatAccessPolicyHistory] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CloseInteractionContext] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[CollaborativeDeal] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CompleteCollaborativeDeal] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[ConfirmDealDelivery] TO [passby_backend];
DENY EXECUTE ON OBJECT::[dbo].[ConfirmDealDeliveryStage] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[ConfirmDealHandover] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[ConfirmUserPhoneNumber] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[ConnectionStatusCode] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateDealParticipant] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateDelivererOrder] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateDeliveryRequesterOrder] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateIdentityVerification] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateInteractionContext] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreatePaymentOperationAttempt] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateReviewToUser] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[CreateTrustedConnectionRequest] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealEditableFields] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealExecutionStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealNegotiation] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealParticipant] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealParticipantSource] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealParticipantStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealPhoneParticipant] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealPhoneParticipantStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealRevision] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DealRevisionChange] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[Deliverer] ([userId]) TO [passby_backend];
DENY DELETE, INSERT ON OBJECT::[dbo].[DelivererIntent] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([authorDelivererUserId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([createdAtUtc]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([delivererIntentId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([orderStatusCode]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([validFrom]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DelivererIntent] ([validTo]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DelivererIntentHistory] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequester] ([userId]) TO [passby_backend];
DENY DELETE, INSERT ON OBJECT::[dbo].[DeliveryRequesterIntent] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([authorDeliveryRequesterUserId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([createdAtUtc]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([deliveryRequesterIntentId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([deliveryRequesterShipmentId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([orderStatusCode]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([validFrom]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntent] ([validTo]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DeliveryRequesterIntentHistory] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterShipment] ([deliveryRequesterShipmentId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[DeliveryRequesterShipment] ([ownerDeliveryRequesterUserId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[DeliveryRequesterShipmentHistory] TO [passby_backend];
DENY DELETE, INSERT, SELECT, UPDATE ON OBJECT::[dbo].[DeliverySecret] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[FailCollaborativeDeal] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[FindUserByConfirmedPhoneNumber] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[GetDealDeliverySecretForVerification] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[GetNextDealPaymentOperation] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[GetUserTrustedConnections] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[IDCardData] ([documentId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[IdentityVerification] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[IdentityVerification] TO [passby_backend];
DENY INSERT, UPDATE ON OBJECT::[dbo].[InteractionContext] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[InteractionParticipantRole] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[InteractionStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[MerchantAccount] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[OrderStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[ParticipantRole] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[PasswordCredential] ([credentialId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[PaymentOperationType] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[PricingPolicy] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[PricingPolicyHistory] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[ProposeDealRevision] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[RejectInteractionContext] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[RequestInitiator] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[RespondDealPhoneParticipant] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[RespondTrustedConnectionRequest] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[ReviewToUser] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[SearchCompatibleOrders] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[SelectDealPaymentMethod] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[SelectedPaymentMethod] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[SendUserMessage] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[SetDelivererOrderStatus] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[SetDeliveryRequesterOrderStatus] TO [passby_backend];
GRANT EXECUTE ON OBJECT::[dbo].[TerminateTrustedConnection] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[TrustedConnection] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[TrustedConnectionRequest] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserAccount] ([credentialId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserAccount] ([phoneConfirmedAtUtc]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserAccount] ([phoneNumber]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserAccount] ([userId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[UserMessage] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserPaymentMethod] ([paymentMethodId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserPaymentMethod] ([userId]) TO [passby_backend];
DENY DELETE, INSERT ON OBJECT::[dbo].[UserSettings] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[UserSettings] ([userId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[ValidatedDocument] ([documentId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[ValidatedDocument] ([userId]) TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[ValidatedDocument] ([verificationProviderId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vCollaborativeDealDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealDeliveryState] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealParticipantDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealPaymentReversalDetails] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vDealPaymentReversalDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealPaymentState] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealPhoneParticipantDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealRepeatedPaymentOperations] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vDealRepeatedPaymentOperations] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealReviewEligibility] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vDealReviewEligibility] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealRevisionDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDealSelectedPaymentMethod] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDelivererIntentDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDelivererPublicOrderDetails] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vDelivererPublicOrderDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDeliveryRequesterIntentDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vDeliveryRequesterPublicOrderDetails] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vDeliveryRequesterPublicOrderDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[VerificationOutcome] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[VerificationOutcome] TO [passby_backend];
DENY UPDATE ON OBJECT::[dbo].[VerificationProvider] ([providerId]) TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vInteractionContextDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vInteractionParticipant] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vTrustedConnectionDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserActivityStatistics] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserActivityStatistics] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserDealActivity] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserDealActivity] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserGeographicActivity] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserGeographicActivity] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserInteractionActivity] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserInteractionActivity] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserOrderHistory] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserOrderHistory] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserPaymentMethodDetails] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserPaymentMethodDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserPublicProfile] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserPublicProfile] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserReviewDetails] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserReviewDetails] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserRoleRating] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserRoleRating] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[vUserVerificationStatus] TO [passby_backend];
GRANT SELECT ON OBJECT::[dbo].[vUserVerificationStatus] TO [passby_backend];
DENY DELETE, INSERT, UPDATE ON OBJECT::[dbo].[WFPOperationAttempt] TO [passby_backend];
GRANT CONNECT TO [passby_backend];';

-- Зайві явні дозволи не відкликаються навмання. Розбіжність повертає міграцію назад.
DECLARE @actual binary(32);
SELECT @actual=HASHBYTES('SHA2_256',STRING_AGG(CONVERT(nvarchar(max),s.line),N'|')
    WITHIN GROUP (ORDER BY s.line COLLATE Latin1_General_100_BIN2))
FROM sys.database_permissions p
CROSS APPLY(SELECT CONCAT(p.class_desc COLLATE DATABASE_DEFAULT,N':',
  CASE p.class WHEN 0 THEN N'' WHEN 3 THEN SCHEMA_NAME(p.major_id) COLLATE DATABASE_DEFAULT
       WHEN 1 THEN CONCAT(OBJECT_SCHEMA_NAME(p.major_id) COLLATE DATABASE_DEFAULT,N'.',OBJECT_NAME(p.major_id) COLLATE DATABASE_DEFAULT)
       ELSE N'?' END,N':',
  CASE WHEN p.class=1 AND p.minor_id>0 THEN COL_NAME(p.major_id,p.minor_id) COLLATE DATABASE_DEFAULT ELSE N'' END,
  N':',p.permission_name COLLATE DATABASE_DEFAULT,N':',p.state_desc COLLATE DATABASE_DEFAULT) AS line) s
WHERE p.grantee_principal_id=USER_ID(N'passby_backend');
IF @actual IS NULL OR @actual<>0x89a0d6a6ad26f86341343be25efac27d110383059796067afc85bddadcd4a081
    THROW 56009,N'Явні права не відповідають еталону. Звір додаткові дозволи та колонки passby_backend.',1;

SET @phase=N'Перевірка виконання процедур від імені passby_backend';
DECLARE @exec TABLE(n sysname, allowed int);
INSERT @exec VALUES
(N'AcceptCollaborativeDeal',1),
(N'AcceptInteractionContext',1),
(N'AcquireInteractionIntentLocks',0),
(N'AcquireTrustedConnectionPairLock',0),
(N'AssertTrustedConnectionUsersEligible',0),
(N'CloseInteractionContext',1),
(N'CompleteCollaborativeDeal',1),
(N'ConfirmDealDelivery',1),
(N'ConfirmDealDeliveryStage',0),
(N'ConfirmDealHandover',1),
(N'ConfirmUserPhoneNumber',1),
(N'CreateDealParticipant',1),
(N'CreateDelivererOrder',1),
(N'CreateDeliveryRequesterOrder',1),
(N'CreateIdentityVerification',1),
(N'CreateInteractionContext',1),
(N'CreatePaymentOperationAttempt',1),
(N'CreateReviewToUser',1),
(N'CreateTrustedConnectionRequest',1),
(N'FailCollaborativeDeal',1),
(N'FindUserByConfirmedPhoneNumber',1),
(N'GetDealDeliverySecretForVerification',1),
(N'GetNextDealPaymentOperation',1),
(N'GetUserTrustedConnections',1),
(N'ProposeDealRevision',1),
(N'RejectInteractionContext',1),
(N'RespondDealPhoneParticipant',1),
(N'RespondTrustedConnectionRequest',1),
(N'SearchCompatibleOrders',1),
(N'SelectDealPaymentMethod',1),
(N'SendUserMessage',1),
(N'SetDelivererOrderStatus',1),
(N'SetDeliveryRequesterOrderStatus',1),
(N'TerminateTrustedConnection',1);
DECLARE @switched bit=0,@bad bit=0;
EXECUTE AS USER=N'passby_backend';
SET @switched=1;
IF EXISTS (SELECT 1 FROM @exec WHERE ISNULL(HAS_PERMS_BY_NAME(N'dbo.'+QUOTENAME(n),N'OBJECT',N'EXECUTE'),-1)<>allowed)
 OR COALESCE(HAS_PERMS_BY_NAME(N'dbo.DeliverySecret',N'OBJECT',N'SELECT'),1)<>0
 OR COALESCE(HAS_PERMS_BY_NAME(N'dbo.IdentityVerification',N'OBJECT',N'INSERT'),1)<>0
 OR COALESCE(HAS_PERMS_BY_NAME(N'dbo.UserAccount',N'OBJECT',N'UPDATE',N'phoneConfirmedAtUtc',N'COLUMN'),1)<>0
 SET @bad=1;
REVERT;
SET @switched=0;
IF @bad=1 THROW 56010,N'Неочікувані ефективні права passby_backend.',1;
IF XACT_STATE()<>1 OR @@TRANCOUNT<>1 THROW 56011,N'Некоректний стан транзакції.',1;
COMMIT TRANSACTION;
PRINT N'PassBy Sprint 3–4 · COMMIT. Запусти Postflight у цій БД.';
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    IF @switched=1 REVERT;
    PRINT CONCAT(N'PassBy · зупинено на етапі ',@phase,N' · SQL ',ERROR_NUMBER(),N' · рядок ',ERROR_LINE());
    THROW;
END CATCH;
