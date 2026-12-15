SET NOCOUNT ON;
DECLARE @r TABLE(seq int IDENTITY, checkName nvarchar(110), issue nvarchar(max));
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
INSERT @r SELECT N'Цільова БД',CASE WHEN NOT EXISTS (SELECT 1 FROM sys.databases WHERE database_id=DB_ID() AND name<>N'master'
  AND is_read_only=0 AND state=0 AND compatibility_level>=150 AND collation_name=N'Latin1_General_100_CI_AS_SC_UTF8') THEN N'Потрібна доступна для запису БД проєкту, UTF8 Latin1_General_100_CI_AS_SC_UTF8 і сумісність від 150.' END;
INSERT @r SELECT N'Прикладний користувач',CASE WHEN NOT EXISTS (SELECT 1 FROM sys.database_principals p WHERE p.name=N'passby_backend'
        AND p.type IN ('S','U','E','X','G') AND p.principal_id<>1)
 OR EXISTS(SELECT 1 FROM sys.database_role_members WHERE member_principal_id=USER_ID(N'passby_backend'))
 OR EXISTS(SELECT 1 FROM sys.schemas WHERE principal_id=USER_ID(N'passby_backend'))
 OR EXISTS(SELECT 1 FROM sys.objects WHERE principal_id=USER_ID(N'passby_backend')) THEN N'Потрібен користувач passby_backend без додаткових ролей та без володіння схемами чи об’єктами.' END;
INSERT @r SELECT N'Повноваження',CASE WHEN ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',N'CONTROL'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(N'dbo',N'SCHEMA',N'ALTER'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',N'VIEW DEFINITION'),0)<>1
 OR ISNULL(HAS_PERMS_BY_NAME(N'passby_backend',N'USER',N'IMPERSONATE'),0)<>1
 OR EXISTS (SELECT 1 FROM (VALUES (N'CREATE TABLE'),(N'CREATE PROCEDURE'),(N'CREATE VIEW')) p(permissionName)
    WHERE ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',p.permissionName),0)<>1) THEN N'Перевір CONTROL DATABASE, ALTER схеми dbo, VIEW DEFINITION, CREATE TABLE/VIEW/PROCEDURE та IMPERSONATE для passby_backend.' END;
INSERT @r SELECT N'Збережені таблиці',CASE WHEN @different IS NOT NULL THEN CONCAT(N'Відсутні або інші колонки у таблицях: ',@different) END;
INSERT @r SELECT N'Версія угод та платежів',CASE WHEN NOT EXISTS (SELECT 1 FROM sys.tables WHERE object_id=OBJECT_ID(N'dbo.CollaborativeDeal',N'U')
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
     AND COL_NAME(f.referenced_object_id,f.referenced_column_id)=N'collaborativeDealId') THEN N'Очікуються стара temporal-пара CollaborativeDeal і CollaborativeDealHistory та PaymentOperationAttempt з FK до collaborativeDealId.' END;
INSERT @r SELECT N'Початкові об’єкти',CASE WHEN EXISTS (SELECT 1 FROM (VALUES (N'CreateDelivererOrder',N'P'),(N'CreateDeliveryRequesterOrder',N'P'),(N'SetDelivererOrderStatus',N'P'),(N'SetDeliveryRequesterOrderStatus',N'P'),(N'CreateInteractionContext',N'P'),(N'AcceptInteractionContext',N'P'),(N'RejectInteractionContext',N'P'),(N'CloseInteractionContext',N'P'),(N'SendUserMessage',N'P'),(N'AcquireInteractionIntentLocks',N'P'),(N'AcceptCollaborativeDeal',N'P'),(N'FailCollaborativeDeal',N'P'),(N'CompleteCollaborativeDeal',N'P'),(N'ConfirmDealHandover',N'P'),(N'ConfirmDealDelivery',N'P'),(N'CreatePaymentOperationAttempt',N'P'),(N'vCollaborativeDealDetails',N'V'),(N'vDelivererIntentDetails',N'V'),(N'vDeliveryRequesterIntentDetails',N'V'),(N'vInteractionContextDetails',N'V'),(N'TR_UserAccount_CreateUserSettings',N'TR'),(N'TR_PricingPolicy_BlockInsertDelete',N'TR'),(N'TR_DelivererIntent_ImmutableFinalStates',N'TR'),(N'TR_DeliveryRequesterIntent_ImmutableFinalStates',N'TR')) x(n,k)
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
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE schema_id=SCHEMA_ID(N'dbo') AND (is_disabled=1 OR is_not_trusted=1)) THEN N'Перевір модулі Sprint 2, п’ять temporal-пар, PK, просторові індекси, унікальність запитів верифікації і довіру до FK/CHECK.' END;
INSERT @r SELECT N'Конфлікти імен',CASE WHEN EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'AcquireTrustedConnectionPairLock',N'AllowedProposedRole',N'AssertTrustedConnectionUsersEligible',N'ConfirmDealDeliveryStage',N'ConfirmUserPhoneNumber',N'ConnectionStatusCode',N'CreateDealParticipant',N'CreateIdentityVerification',N'CreateReviewToUser',N'CreateTrustedConnectionRequest',N'DealEditableFields',N'DealNegotiation',N'DealParticipant',N'DealParticipantSource',N'DealParticipantStatus',N'DealPhoneParticipant',N'DealPhoneParticipantStatus',N'DealRevision',N'DealRevisionChange',N'DeliverySecret',N'FindUserByConfirmedPhoneNumber',N'GetDealDeliverySecretForVerification',N'GetNextDealPaymentOperation',N'GetUserTrustedConnections',N'InteractionParticipantRole',N'MerchantAccount',N'ParticipantRole',N'PaymentOperationType',N'ProposeDealRevision',N'RespondDealPhoneParticipant',N'RespondTrustedConnectionRequest',N'ReviewToUser',N'SearchCompatibleOrders',N'SelectDealPaymentMethod',N'SelectedPaymentMethod',N'TR_CollaborativeDeal_ActiveTrustedConnections',N'TR_CollaborativeDeal_RequesterParticipant',N'TerminateTrustedConnection',N'TrustedConnection',N'TrustedConnectionRequest',N'WFPOperationAttempt',N'vDealDeliveryState',N'vDealParticipantDetails',N'vDealPaymentReversalDetails',N'vDealPaymentState',N'vDealPhoneParticipantDetails',N'vDealRepeatedPaymentOperations',N'vDealReviewEligibility',N'vDealRevisionDetails',N'vDealSelectedPaymentMethod',N'vDelivererPublicOrderDetails',N'vDeliveryRequesterPublicOrderDetails',N'vInteractionParticipant',N'vTrustedConnectionDetails',N'vUserActivityStatistics',N'vUserDealActivity',N'vUserGeographicActivity',N'vUserInteractionActivity',N'vUserOrderHistory',N'vUserPaymentMethodDetails',N'vUserPublicProfile',N'vUserReviewDetails',N'vUserRoleRating',N'vUserVerificationStatus',N'CK_UserAccount_ConfirmedPhoneFormat',N'CK_UserAccount_PhoneConfirmation'))
 OR EXISTS(SELECT 1 FROM (VALUES (N'UserAccount',N'UX_UserAccount_PhoneNumber'),(N'ValidatedDocument',N'IX_ValidatedDocument_User'),(N'IdentityVerification',N'IX_IdentityVerification_DocumentLatest'),(N'UserPaymentMethod',N'IX_UserPaymentMethod_User')) x(t,n) JOIN sys.indexes i ON i.object_id=OBJECT_ID(N'dbo.'+x.t) AND i.name=x.n)
 OR EXISTS(SELECT 1 FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND name IN (N'CreateCollaborativeDeal',N'UpdateCollaborativeDealDraft') AND type<>'P') THEN N'Виявлено об’єкти наступної версії або конфлікт імен. Повторний чи частковий запуск не підтримується.' END;
INSERT @r SELECT N'Залежності й видимість',CASE WHEN EXISTS (SELECT 1 FROM sys.foreign_keys WHERE referenced_object_id IN (OBJECT_ID(N'dbo.CollaborativeDeal'),OBJECT_ID(N'dbo.CollaborativeDealHistory'),OBJECT_ID(N'dbo.PaymentOperationAttempt'),OBJECT_ID(N'dbo.CreateCollaborativeDeal'),OBJECT_ID(N'dbo.UpdateCollaborativeDealDraft'))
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
    (SELECT object_id FROM sys.objects WHERE schema_id=SCHEMA_ID(N'dbo') AND type IN ('P','V','TR'))) THEN N'Перевір сторонні залежності, тригери, підписи модулів та політики фільтрації рядків.' END;
-- Окрема компіляція дає діагностику навіть за відсутності об’єкта або стовпця.
DECLARE @probes TABLE(seq int IDENTITY, title nvarchar(110), probe nvarchar(max), reason nvarchar(500));
INSERT @probes VALUES
(N'CollaborativeDeal: дані',N'SELECT @bad=CASE WHEN EXISTS (SELECT 1 FROM dbo.CollaborativeDeal) THEN 1 ELSE 0 END;',N'Є дані. Заміна заборонена до погодження окремої міграції даних.'),
(N'CollaborativeDealHistory: дані',N'SELECT @bad=CASE WHEN EXISTS (SELECT 1 FROM dbo.CollaborativeDealHistory) THEN 1 ELSE 0 END;',N'Є дані. Заміна заборонена до погодження окремої міграції даних.'),
(N'PaymentOperationAttempt: дані',N'SELECT @bad=CASE WHEN EXISTS (SELECT 1 FROM dbo.PaymentOperationAttempt) THEN 1 ELSE 0 END;',N'Є дані. Заміна заборонена до погодження окремої міграції даних.'),
(N'Телефони',N'SELECT @bad=CASE WHEN EXISTS (SELECT 1 FROM dbo.UserAccount WHERE phoneNumber IS NOT NULL GROUP BY phoneNumber HAVING COUNT_BIG(*)>1) THEN 1 ELSE 0 END;',N'Є повторні ненульові phoneNumber. Потрібне окреме рішення щодо унікальності.'),
(N'Коди та політики',N'SELECT @bad=CASE WHEN (SELECT COUNT_BIG(*) FROM dbo.OrderStatus WHERE orderStatusCode IN (N''Cancelled'',N''Draft'',N''Private'',N''Published''))<>4 OR
   (SELECT COUNT_BIG(*) FROM dbo.InteractionStatus WHERE interactionStatusCode IN (N''Mutual'',N''Rejected'',N''Unilateral''))<>3 OR
   (SELECT COUNT_BIG(*) FROM dbo.DealExecutionStatus WHERE dealExecutionStatusCode IN (N''AwaitingHandover'',N''AwaitingPayout'',N''Draft'',N''Failed'',N''Fulfilled'',N''InTransit''))<>6 OR
   (SELECT COUNT_BIG(*) FROM dbo.RequestInitiator WHERE requestInitiatorCode IN (N''Deliverer'',N''DeliveryRequester''))<>2 OR
   (SELECT COUNT_BIG(*) FROM dbo.AttemptStatus WHERE attemptStatusCode IN (N''CommunicationError'',N''ProviderPending'',N''ProviderRejected'',N''Succeeded''))<>4 OR
   (SELECT COUNT_BIG(*) FROM dbo.ChatAccessPolicy WHERE interactionStatusCode IN (N''Mutual'',N''Rejected'',N''Unilateral''))<>3 OR
   (SELECT COUNT_BIG(*) FROM dbo.PricingPolicy)<>1 OR
   NOT EXISTS (SELECT 1 FROM dbo.PricingPolicy WHERE commissionRate BETWEEN 0 AND 1) OR
   (SELECT COUNT_BIG(*) FROM dbo.VerificationOutcome WHERE verificationCode IN (N''DocumentExpired'',N''DocumentRevoked'',N''IdentityMismatch'',N''ProviderUnavailable'',N''Succeeded''))<>5 OR
   NOT EXISTS (SELECT 1 FROM dbo.VerificationProvider WHERE providerCode=''MockBank'' AND isEnabled=1) THEN 1 ELSE 0 END;',N'Бракує базового коду, чинного MockBank або однозначної політики ціноутворення.');
DECLARE @i int=1,@title nvarchar(110),@probe nvarchar(max),@why nvarchar(500),@bad bit;
WHILE @i<=(SELECT COUNT(*) FROM @probes)
BEGIN
    SELECT @title=title,@probe=probe,@why=reason,@bad=NULL FROM @probes WHERE seq=@i;
    BEGIN TRY
        EXEC sys.sp_executesql @probe,N'@bad bit OUTPUT',@bad OUTPUT;
        INSERT @r VALUES(@title,CASE WHEN ISNULL(@bad,1)=1 THEN @why END);
    END TRY
    BEGIN CATCH
        INSERT @r VALUES(@title,CONCAT(N'Неможливо перевірити. SQL ',ERROR_NUMBER(),N' · ',ERROR_MESSAGE()));
    END CATCH;
    SET @i+=1;
END;
-- Нова phoneConfirmedAtUtc спочатку NULL для кожного акаунта. Старі номери не переформатовуються.
SELECT checkName AS [Перевірка], IIF(issue IS NULL,'PASS','BLOCK') AS [Результат],issue AS [Пояснення]
FROM @r ORDER BY seq;
