/*
    PassBy | Script 40: Order availability consistency (revision 3: collation-safe checks and stored procedure definition hash)
    Aligns dbo.vDelivererIntentDetails and dbo.vDeliveryRequesterIntentDetails
    with author eligibility. Adjusts only the four initial predicates in
    dbo.CreateInteractionContext to preserve the previous validation order.
    No table or public interface changes.

    Run as dbo/db_owner, in a dedicated session with no open transaction.
    0 = execute all checks and roll back (default); 1 = commit.
    Baseline definition hashes are from the diagnostic output for PassBy.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

DECLARE @Apply bit = 0;
DECLARE @ExpectedDatabase sysname = N'PassBy';

IF DB_NAME() <> @ExpectedDatabase
    THROW 59940, N'Wrong database. Check the connection and ExpectedDatabase.', 1;
IF @@TRANCOUNT <> 0
    THROW 59940, N'Run in a session without an open transaction.', 1;
IF USER_NAME() <> N'dbo' AND ISNULL(IS_ROLEMEMBER(N'db_owner'), 0) <> 1
    THROW 59940, N'Run as dbo or a db_owner member.', 1;

DECLARE @Targets TABLE
(
    seq int PRIMARY KEY,
    objectId int NULL,
    viewName sysname NOT NULL,
    authorExpression nvarchar(128) NOT NULL,
    roleCode varchar(64) NOT NULL,
    expectedHash varbinary(32) NOT NULL
);
INSERT @Targets VALUES
(1, OBJECT_ID(N'dbo.vDelivererIntentDetails', N'V'),
    N'vDelivererIntentDetails', N'd.authorDelivererUserId', N'Deliverer',
    0x00C8426F91B7FE0404FE5FF939705C6215AAE03CD59BC03A2C21CE2FC60505BE),
(2, OBJECT_ID(N'dbo.vDeliveryRequesterIntentDetails', N'V'),
    N'vDeliveryRequesterIntentDetails', N'r.authorDeliveryRequesterUserId', N'DeliveryRequester',
    0x0658505CD3B6AE590A47FF6B3C3110A425501D36A8F1A82E8DC78DFA164D6F6D);

DECLARE @ProfileId int = OBJECT_ID(N'dbo.vUserPublicProfile', N'V');
DECLARE @ProcedureId int = OBJECT_ID(N'dbo.CreateInteractionContext', N'P');
DECLARE @ProcedureHash varbinary(32);
DECLARE @ExpectedNewProcedureHash varbinary(32);
DECLARE @BeforeColumns TABLE
(
    object_id int, column_id int, name sysname,
    system_type_id tinyint, user_type_id int, max_length smallint,
    precision tinyint, scale tinyint, collation_name sysname NULL,
    is_nullable bit, is_ansi_padded bit,
    is_xml_document bit, xml_collection_id int
);
DECLARE @AfterColumns TABLE
(
    object_id int, column_id int, name sysname,
    system_type_id tinyint, user_type_id int, max_length smallint,
    precision tinyint, scale tinyint, collation_name sysname NULL,
    is_nullable bit, is_ansi_padded bit,
    is_xml_document bit, xml_collection_id int
);
DECLARE @Reachable TABLE (objectId int PRIMARY KEY);
DECLARE @BeforeParams TABLE
(
    parameter_id int, name sysname, system_type_id tinyint, user_type_id int,
    max_length smallint, precision tinyint, scale tinyint,
    is_output bit, is_readonly bit, has_default_value bit
);
DECLARE @BeforePermissions TABLE
(
    major_id int, minor_id int, grantee_principal_id int,
    grantor_principal_id int, permission_type char(4), permission_state char(1)
);

BEGIN TRY
    BEGIN TRANSACTION;

    IF @ProfileId IS NULL OR @ProcedureId IS NULL
        OR EXISTS (SELECT 1 FROM @Targets WHERE objectId IS NULL)
        THROW 59941, N'Required database objects are missing.', 1;

    IF EXISTS
    (
        SELECT 1 FROM @Targets AS t
        LEFT JOIN sys.sql_modules AS m ON m.object_id = t.objectId
        WHERE m.definition IS NULL
           OR HASHBYTES('SHA2_256', m.definition) <> t.expectedHash
           OR m.uses_ansi_nulls <> 1 OR m.uses_quoted_identifier <> 1
           OR m.is_schema_bound <> 0
    )
        THROW 59942, N'Unexpected baseline definition or module options. No patch applied.', 1;

    IF EXISTS
    (
        SELECT 1 FROM sys.indexes AS i
        JOIN @Targets AS t ON t.objectId = i.object_id
        WHERE i.index_id > 0
    )
        THROW 59943, N'Indexed view detected. ALTER VIEW would affect indexes.', 1;

    SET @ProcedureHash = HASHBYTES('SHA2_256', OBJECT_DEFINITION(@ProcedureId));
    IF @ProcedureHash IS NULL
       OR @ProcedureHash <> 0xAF189BD1B2F806CB431022E66CF2669997A8BB719C720743704743F931A33EEF
        THROW 59944, N'Unexpected CreateInteractionContext definition.', 1;

    IF NOT EXISTS
    (
        SELECT 1 FROM sys.sql_modules
        WHERE object_id = @ProcedureId AND uses_ansi_nulls = 1
          AND uses_quoted_identifier = 1 AND uses_native_compilation = 0
    )
        THROW 59944, N'Unexpected procedure module options.', 1;

    -- ALTER removes signatures from signed modules. Refuse such a deployment.
    IF EXISTS
    (
        SELECT 1 FROM sys.crypt_properties AS cp
        WHERE cp.class = 1 AND
            (cp.major_id = @ProcedureId OR cp.major_id IN (SELECT objectId FROM @Targets))
    )
        THROW 59944, N'Signed module detected. Review signatures first.', 1;

    -- Refuse to add a cycle: follow all local dependencies of the profile.
    INSERT @Reachable VALUES (@ProfileId);
    WHILE 1 = 1
    BEGIN
        INSERT @Reachable (objectId)
        SELECT DISTINCT d.referenced_id
        FROM sys.sql_expression_dependencies AS d
        JOIN @Reachable AS r ON r.objectId = d.referencing_id
        WHERE d.referenced_id IS NOT NULL
          AND NOT EXISTS
              (SELECT 1 FROM @Reachable AS seen WHERE seen.objectId = d.referenced_id);
        IF @@ROWCOUNT = 0 BREAK;
    END;

    IF EXISTS (SELECT 1 FROM @Reachable AS r JOIN @Targets AS t ON t.objectId = r.objectId)
        THROW 59945, N'Circular dependency detected. No patch applied.', 1;

    IF EXISTS
    (
        SELECT 1 FROM sys.sql_expression_dependencies AS d
        JOIN @Reachable AS r ON r.objectId = d.referencing_id
        WHERE d.referenced_id IS NULL
    )
        THROW 59945, N'Unresolved profile dependency. Review dependency graph first.', 1;

    INSERT @BeforeColumns
    SELECT c.object_id, c.column_id, c.name, c.system_type_id, c.user_type_id,
           c.max_length, c.precision, c.scale, c.collation_name,
           c.is_nullable, c.is_ansi_padded, c.is_xml_document, c.xml_collection_id
    FROM sys.columns AS c JOIN @Targets AS t ON t.objectId = c.object_id;

    INSERT @BeforeParams
    SELECT parameter_id, name, system_type_id, user_type_id,
           max_length, precision, scale, is_output, is_readonly, has_default_value
    FROM sys.parameters WHERE object_id = @ProcedureId;

    INSERT @BeforePermissions
    SELECT major_id, minor_id, grantee_principal_id, grantor_principal_id, type, state
    FROM sys.database_permissions
    WHERE class = 1 AND (major_id = @ProcedureId OR major_id IN (SELECT objectId FROM @Targets));

    -- Preserve the actual deployed definitions, changing only the two CASE predicates.
    DECLARE @Seq int = 1, @ViewName sysname, @ObjectId int,
            @AuthorExpression nvarchar(128), @RoleCode varchar(64),
            @Definition nvarchar(max), @NewDefinition nvarchar(max),
            @Anchor nvarchar(128) = N'AND deals.fulfilledDealCount = 0',
            @Predicate nvarchar(max), @HeaderPosition int, @Header nvarchar(max);

    WHILE @Seq <= 2
    BEGIN
        SELECT @ObjectId = objectId, @ViewName = viewName,
               @AuthorExpression = authorExpression, @RoleCode = roleCode
        FROM @Targets WHERE seq = @Seq;

        SET @Definition = OBJECT_DEFINITION(@ObjectId);
        -- Exact anchor must occur twice: target and initiator.
        IF (DATALENGTH(@Definition) - DATALENGTH(REPLACE(
                @Definition COLLATE Latin1_General_100_BIN2, @Anchor, N'')))
                <> 2 * DATALENGTH(@Anchor)
            THROW 59946, N'Unexpected availability predicate layout.', 1;

        SET @Predicate = @Anchor + N'
             AND EXISTS
             (
                 SELECT 1
                 FROM dbo.vUserPublicProfile AS p
                 WHERE p.userId = ' + @AuthorExpression + N'
                   AND p.roleCode = ''' + @RoleCode + N'''
                   AND p.isAvailable = 1
             )';

        SET @NewDefinition = REPLACE(
            @Definition COLLATE Latin1_General_100_BIN2, @Anchor, @Predicate);

        -- ALTER preserves object identity and permissions; accept known header forms only.
        SET @HeaderPosition = CHARINDEX(N'dbo.' + @ViewName, @NewDefinition);
        IF @HeaderPosition <= 0
            THROW 59947, N'Unrecognized view header.', 1;
        SET @Header = UPPER(LEFT(@NewDefinition, @HeaderPosition - 1));
        SET @Header = REPLACE(REPLACE(REPLACE(REPLACE(@Header,
            N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'');
        IF @Header NOT IN (N'CREATEVIEW', N'CREATEORALTERVIEW', N'ALTERVIEW')
            THROW 59947, N'Unrecognized view header.', 1;

        SET @NewDefinition = N'ALTER VIEW ' + SUBSTRING(
            @NewDefinition, @HeaderPosition, 2147483647);
        EXEC sys.sp_executesql @NewDefinition;
        SET @Seq += 1;
    END;

    -- Keep the existing validation precedence in CreateInteractionContext.
    -- The first four checks remain order-only; the later profile checks remain
    -- untouched, as do all THROW codes/messages, locks and the result SELECT.
    DECLARE @OldTarget nvarchar(128) = N'AND isAvailableAsTarget = 1';
    DECLARE @OldInitiator nvarchar(128) = N'AND isAvailableAsInitiator = 1';
    SET @Definition = OBJECT_DEFINITION(@ProcedureId);

    IF (DATALENGTH(@Definition) - DATALENGTH(REPLACE(
            @Definition COLLATE Latin1_General_100_BIN2, @OldTarget, N'')))
            <> 2 * DATALENGTH(@OldTarget)
       OR (DATALENGTH(@Definition) - DATALENGTH(REPLACE(
            @Definition COLLATE Latin1_General_100_BIN2, @OldInitiator, N'')))
            <> 2 * DATALENGTH(@OldInitiator)
        THROW 59946, N'Unexpected procedure predicate layout.', 1;

    SET @NewDefinition = REPLACE(
        @Definition COLLATE Latin1_General_100_BIN2, @OldTarget,
        N'AND orderStatusCode = ''Published'' AND activeDealCount = 0 AND fulfilledDealCount = 0');
    SET @NewDefinition = REPLACE(
        @NewDefinition COLLATE Latin1_General_100_BIN2, @OldInitiator,
        N'AND orderStatusCode IN (''Private'', ''Published'') AND activeDealCount = 0 AND fulfilledDealCount = 0');

    SET @HeaderPosition = CHARINDEX(N'dbo.CreateInteractionContext', @NewDefinition);
    IF @HeaderPosition <= 0
        THROW 59947, N'Unrecognized procedure header.', 1;
    SET @Header = UPPER(LEFT(@NewDefinition, @HeaderPosition - 1));
    SET @Header = REPLACE(REPLACE(REPLACE(REPLACE(@Header,
        N' ', N''), NCHAR(9), N''), NCHAR(13), N''), NCHAR(10), N'');
    IF @Header NOT IN (N'CREATEPROCEDURE', N'CREATEORALTERPROCEDURE', N'ALTERPROCEDURE',
                       N'CREATEPROC', N'CREATEORALTERPROC', N'ALTERPROC')
        THROW 59947, N'Unrecognized procedure header.', 1;
    SET @NewDefinition = N'ALTER PROCEDURE ' + SUBSTRING(
        @NewDefinition, @HeaderPosition, 2147483647);
    -- SQL Server stores ALTER PROCEDURE definitions with CREATE in place
    -- of ALTER. Hash the expected catalog representation, not the DDL batch.
    -- STUFF changes only the first five characters; the body stays byte-exact.
    SET @ExpectedNewProcedureHash = HASHBYTES(
        'SHA2_256', STUFF(@NewDefinition, 1, 5, N'CREATE'));
    EXEC sys.sp_executesql @NewDefinition;

    INSERT @AfterColumns
    SELECT c.object_id, c.column_id, c.name, c.system_type_id, c.user_type_id,
           c.max_length, c.precision, c.scale, c.collation_name,
           c.is_nullable, c.is_ansi_padded, c.is_xml_document, c.xml_collection_id
    FROM sys.columns AS c JOIN @Targets AS t ON t.objectId = c.object_id;

    -- Explicit binary collation on both sides: catalog and table-variable
    -- metadata can use different collations, even in the same database.
    IF EXISTS
    (
        SELECT object_id, column_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               collation_name COLLATE Latin1_General_100_BIN2,
               is_nullable, is_ansi_padded, is_xml_document, xml_collection_id
        FROM @BeforeColumns
        EXCEPT
        SELECT object_id, column_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               collation_name COLLATE Latin1_General_100_BIN2,
               is_nullable, is_ansi_padded, is_xml_document, xml_collection_id
        FROM @AfterColumns
    ) OR EXISTS
    (
        SELECT object_id, column_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               collation_name COLLATE Latin1_General_100_BIN2,
               is_nullable, is_ansi_padded, is_xml_document, xml_collection_id
        FROM @AfterColumns
        EXCEPT
        SELECT object_id, column_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               collation_name COLLATE Latin1_General_100_BIN2,
               is_nullable, is_ansi_padded, is_xml_document, xml_collection_id
        FROM @BeforeColumns
    )
        THROW 59948, N'View column metadata changed. Rolling back.', 1;

    IF EXISTS
    (
        SELECT parameter_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               is_output, is_readonly, has_default_value
        FROM @BeforeParams
        EXCEPT
        SELECT parameter_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               is_output, is_readonly, has_default_value
        FROM sys.parameters WHERE object_id = @ProcedureId
    ) OR EXISTS
    (
        SELECT parameter_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               is_output, is_readonly, has_default_value
        FROM sys.parameters WHERE object_id = @ProcedureId
        EXCEPT
        SELECT parameter_id, name COLLATE Latin1_General_100_BIN2,
               system_type_id, user_type_id, max_length, precision, scale,
               is_output, is_readonly, has_default_value
        FROM @BeforeParams
    )
        THROW 59948, N'Procedure parameter metadata changed. Rolling back.', 1;

    IF EXISTS
    (
        SELECT major_id, minor_id, grantee_principal_id, grantor_principal_id,
               permission_type COLLATE Latin1_General_100_BIN2,
               permission_state COLLATE Latin1_General_100_BIN2
        FROM @BeforePermissions
        EXCEPT
        SELECT major_id, minor_id, grantee_principal_id, grantor_principal_id,
               type COLLATE Latin1_General_100_BIN2,
               state COLLATE Latin1_General_100_BIN2
        FROM sys.database_permissions
        WHERE class = 1 AND (major_id = @ProcedureId OR major_id IN (SELECT objectId FROM @Targets))
    ) OR EXISTS
    (
        SELECT major_id, minor_id, grantee_principal_id, grantor_principal_id,
               type COLLATE Latin1_General_100_BIN2,
               state COLLATE Latin1_General_100_BIN2
        FROM sys.database_permissions
        WHERE class = 1 AND (major_id = @ProcedureId OR major_id IN (SELECT objectId FROM @Targets))
        EXCEPT
        SELECT major_id, minor_id, grantee_principal_id, grantor_principal_id,
               permission_type COLLATE Latin1_General_100_BIN2,
               permission_state COLLATE Latin1_General_100_BIN2
        FROM @BeforePermissions
    )
        THROW 59948, N'Explicit permissions changed. Rolling back.', 1;

    IF EXISTS
    (
        SELECT 1 FROM @Targets AS t
        WHERE NOT EXISTS
        (
            SELECT 1 FROM sys.sql_expression_dependencies AS d
            WHERE d.referencing_id = t.objectId AND d.referenced_id = @ProfileId
        )
    )
        THROW 59949, N'Expected profile dependency not registered.', 1;

    IF ISNULL(OBJECT_ID(N'dbo.CreateInteractionContext', N'P'), -1) <> @ProcedureId
       OR OBJECT_DEFINITION(@ProcedureId) IS NULL
       OR HASHBYTES('SHA2_256', OBJECT_DEFINITION(@ProcedureId)) <> @ExpectedNewProcedureHash
    BEGIN
        SELECT @ProcedureId AS expectedObjectId,
               OBJECT_ID(N'dbo.CreateInteractionContext', N'P') AS actualObjectId,
               @ExpectedNewProcedureHash AS expectedStoredHash,
               HASHBYTES('SHA2_256', OBJECT_DEFINITION(@ProcedureId)) AS actualStoredHash,
               HASHBYTES('SHA2_256', @NewDefinition) AS submittedAlterHash,
               LEFT(OBJECT_DEFINITION(@ProcedureId), 120) AS actualDefinitionPrefix,
               DATALENGTH(STUFF(@NewDefinition, 1, 5, N'CREATE')) AS expectedDefinitionBytes,
               DATALENGTH(OBJECT_DEFINITION(@ProcedureId)) AS actualDefinitionBytes;
        THROW 59949, N'Unexpected procedure definition or identity after ALTER.', 1;
    END;

    SELECT N'CreateInteractionContext' AS procedureName,
           @ProcedureHash AS beforeHash,
           HASHBYTES('SHA2_256', OBJECT_DEFINITION(@ProcedureId)) AS afterHash;

    -- Postflight: ensure neither view reports availability for an unavailable author.
    -- Also verify flags against the existing order/deal rules for every visible row.
    -- Dynamic SQL forces compilation after the ALTER statements.
    EXEC sys.sp_executesql N'
        IF EXISTS
        (
            SELECT 1 FROM dbo.vDelivererIntentDetails AS d
            CROSS APPLY (SELECT CASE WHEN EXISTS
                (SELECT 1 FROM dbo.vUserPublicProfile AS p
                 WHERE p.userId = d.authorDelivererUserId
                   AND p.roleCode = ''Deliverer'' AND p.isAvailable = 1)
                THEN 1 ELSE 0 END AS authorAvailable) AS a
            WHERE ISNULL(CONVERT(int, d.isAvailableAsTarget), -1) <>
                CASE WHEN d.orderStatusCode = ''Published''
                  AND d.activeDealCount = 0 AND d.fulfilledDealCount = 0
                  AND a.authorAvailable = 1 THEN 1 ELSE 0 END
               OR ISNULL(CONVERT(int, d.isAvailableAsInitiator), -1) <>
                CASE WHEN d.orderStatusCode IN (''Private'', ''Published'')
                  AND d.activeDealCount = 0 AND d.fulfilledDealCount = 0
                  AND a.authorAvailable = 1 THEN 1 ELSE 0 END
        ) THROW 59950, N''Deliverer availability invariant failed.'', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.vDeliveryRequesterIntentDetails AS r
            CROSS APPLY (SELECT CASE WHEN EXISTS
                (SELECT 1 FROM dbo.vUserPublicProfile AS p
                 WHERE p.userId = r.authorDeliveryRequesterUserId
                   AND p.roleCode = ''DeliveryRequester'' AND p.isAvailable = 1)
                THEN 1 ELSE 0 END AS authorAvailable) AS a
            WHERE ISNULL(CONVERT(int, r.isAvailableAsTarget), -1) <>
                CASE WHEN r.orderStatusCode = ''Published''
                  AND r.activeDealCount = 0 AND r.fulfilledDealCount = 0
                  AND a.authorAvailable = 1 THEN 1 ELSE 0 END
               OR ISNULL(CONVERT(int, r.isAvailableAsInitiator), -1) <>
                CASE WHEN r.orderStatusCode IN (''Private'', ''Published'')
                  AND r.activeDealCount = 0 AND r.fulfilledDealCount = 0
                  AND a.authorAvailable = 1 THEN 1 ELSE 0 END
        ) THROW 59950, N''Requester availability invariant failed.'', 1;

        SELECT delivererIntentId, authorDelivererUserId, orderStatusCode,
               isAvailableAsTarget, isAvailableAsInitiator
        FROM dbo.vDelivererIntentDetails WHERE delivererIntentId = 6;
        SELECT deliveryRequesterIntentId, authorDeliveryRequesterUserId, orderStatusCode,
               isAvailableAsTarget, isAvailableAsInitiator
        FROM dbo.vDeliveryRequesterIntentDetails WHERE deliveryRequesterIntentId = 19;
    ';

    SELECT t.viewName, t.expectedHash AS beforeHash,
           HASHBYTES('SHA2_256', OBJECT_DEFINITION(t.objectId)) AS afterHash
    FROM @Targets AS t ORDER BY t.seq;

    -- Report direct consumers for further regression testing.
    SELECT DISTINCT t.viewName AS changedView,
           OBJECT_SCHEMA_NAME(d.referencing_id) AS consumerSchema,
           OBJECT_NAME(d.referencing_id) AS consumerName
    FROM sys.sql_expression_dependencies AS d
    JOIN @Targets AS t ON t.objectId = d.referenced_id
    ORDER BY changedView, consumerSchema, consumerName;

    IF @Apply = 1
    BEGIN
        COMMIT TRANSACTION;
        SELECT N'COMMITTED' AS patchStatus;
    END
    ELSE
    BEGIN
        ROLLBACK TRANSACTION;
        SELECT N'PREVIEW_PASSED_ROLLED_BACK' AS patchStatus;
    END;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
