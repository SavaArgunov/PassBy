/*
PassBy | Unified read-only database audit | v5
Revision: 2026-12-13 | Sprint 3-4 (scripts 1-37)
Source: PassBy_Audit_Query(4)(1).sql, baseline audit 2026-12-13,
        and subsequent SQL contracts in the project conversation.
Run in PassBy_Sprint3-4 as dbo, or a principal with full metadata
visibility, SELECT on audited objects and IMPERSONATE on passby_backend.
Single batch; no GO, persistent DDL, DML, or procedure execution.
Only table variables and read-only queries (including dynamic SELECT).
Business data: counts and status distributions, not individual records.
Reference/configuration data is restricted to explicit known columns.
Full SQL definitions and extended properties are included: review them
for hardcoded secrets before sharing the export outside the team.
This is a snapshot, NOT functional, concurrency, or integration testing.
A missing object or failed optional query is reported explicitly.
*/
SET NOCOUNT ON;

IF DB_NAME() <> N'PassBy'
    THROW 52100, N'Incorrect target database.', 1;

IF @@TRANCOUNT <> 0
    THROW 52101, N'An active transaction already exists.', 1;


------------------------------------------------------
-- 01. DATABASE INFORMATION
------------------------------------------------------

PRINT '01. DATABASE INFORMATION';

SELECT
    N'5.0' AS auditVersion,
    SYSUTCDATETIME() AS auditCreatedAtUtc,
    SERVERPROPERTY('EngineEdition') AS engineEdition,
    SERVERPROPERTY('ProductVersion') AS productVersion,
    @@VERSION AS serverVersion,
    DB_NAME() AS databaseName,
    USER_NAME() AS databaseUser;

SELECT
    name,
    collation_name,
    compatibility_level,
    recovery_model_desc,
    snapshot_isolation_state_desc,
    is_read_committed_snapshot_on,
    is_recursive_triggers_on,
    is_auto_create_stats_on,
    is_auto_update_stats_on
FROM sys.databases
WHERE database_id = DB_ID();


------------------------------------------------------
-- 02. DATABASE OBJECTS
------------------------------------------------------

PRINT '02. DATABASE OBJECTS';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,
    o.type_desc AS objectType,
    OBJECT_NAME(o.parent_object_id) AS parentObject,
    o.create_date,
    o.modify_date
FROM sys.objects AS o
WHERE o.is_ms_shipped = 0
ORDER BY
    o.type_desc,
    schemaName,
    objectName;


------------------------------------------------------
-- 03. OBJECT SUMMARY
------------------------------------------------------

PRINT '03. OBJECT SUMMARY';

SELECT
    type_desc AS objectType,
    COUNT(*) AS objectCount
FROM sys.objects
WHERE is_ms_shipped = 0
GROUP BY type_desc
ORDER BY type_desc;


------------------------------------------------------
-- 04. TABLES AND TEMPORAL CONFIGURATION
------------------------------------------------------

PRINT '04. TABLES AND TEMPORAL CONFIGURATION';

SELECT
    SCHEMA_NAME(t.schema_id) AS schemaName,
    t.name AS tableName,
    t.temporal_type_desc,

    OBJECT_SCHEMA_NAME(t.history_table_id)
        AS historySchema,

    OBJECT_NAME(t.history_table_id)
        AS historyTable,

    t.history_retention_period,
    t.history_retention_period_unit_desc,

    COL_NAME(t.object_id, p.start_column_id)
        AS periodStartColumn,

    COL_NAME(t.object_id, p.end_column_id)
        AS periodEndColumn

FROM sys.tables AS t

LEFT JOIN sys.periods AS p
    ON p.object_id = t.object_id

WHERE t.is_ms_shipped = 0

ORDER BY schemaName, tableName;


------------------------------------------------------
-- 05. TABLE ROW COUNTS
------------------------------------------------------

PRINT '05. TABLE ROW COUNTS';

SELECT
    SCHEMA_NAME(t.schema_id) AS schemaName,
    t.name AS tableName,
    SUM(p.rows) AS approximateRowCount
FROM sys.tables AS t
INNER JOIN sys.partitions AS p
    ON p.object_id = t.object_id
   AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
GROUP BY
    t.schema_id,
    t.name
ORDER BY schemaName, tableName;


------------------------------------------------------
-- 06. TABLE AND VIEW COLUMNS
------------------------------------------------------

PRINT '06. TABLE AND VIEW COLUMNS';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,
    o.type_desc AS objectType,

    c.column_id,
    c.name AS columnName,

    TYPE_NAME(c.user_type_id) AS dataType,

    c.max_length,
    c.precision,
    c.scale,

    c.is_nullable,
    c.is_identity,

    ic.seed_value AS identitySeed,
    ic.increment_value AS identityIncrement,

    c.is_computed,
    cc.definition AS computedDefinition,
    cc.is_persisted,

    dc.name AS defaultConstraint,
    dc.definition AS defaultDefinition,

    c.generated_always_type_desc,
    c.is_hidden,
    c.collation_name

FROM sys.columns AS c

INNER JOIN sys.objects AS o
    ON o.object_id = c.object_id

LEFT JOIN sys.identity_columns AS ic
    ON ic.object_id = c.object_id
   AND ic.column_id = c.column_id

LEFT JOIN sys.computed_columns AS cc
    ON cc.object_id = c.object_id
   AND cc.column_id = c.column_id

LEFT JOIN sys.default_constraints AS dc
    ON dc.object_id = c.default_object_id

WHERE o.is_ms_shipped = 0
  AND o.type IN ('U', 'V')

ORDER BY
    schemaName,
    objectName,
    c.column_id;


------------------------------------------------------
-- 07. PRIMARY AND UNIQUE KEYS
------------------------------------------------------

PRINT '07. PRIMARY AND UNIQUE KEYS';

SELECT
    SCHEMA_NAME(t.schema_id) AS schemaName,
    t.name AS tableName,

    kc.name AS constraintName,
    kc.type_desc AS constraintType,

    c.name AS columnName,
    ic.key_ordinal

FROM sys.key_constraints AS kc

INNER JOIN sys.tables AS t
    ON t.object_id = kc.parent_object_id

INNER JOIN sys.index_columns AS ic
    ON ic.object_id = t.object_id
   AND ic.index_id = kc.unique_index_id

INNER JOIN sys.columns AS c
    ON c.object_id = t.object_id
   AND c.column_id = ic.column_id

WHERE ic.key_ordinal > 0

ORDER BY
    schemaName,
    tableName,
    constraintName,
    ic.key_ordinal;


------------------------------------------------------
-- 08. FOREIGN KEYS
------------------------------------------------------

PRINT '08. FOREIGN KEYS';

SELECT
    fk.name AS foreignKeyName,

    OBJECT_SCHEMA_NAME(fk.parent_object_id)
        AS sourceSchema,

    OBJECT_NAME(fk.parent_object_id)
        AS sourceTable,

    COL_NAME(
        fkc.parent_object_id,
        fkc.parent_column_id
    ) AS sourceColumn,

    OBJECT_SCHEMA_NAME(fk.referenced_object_id)
        AS targetSchema,

    OBJECT_NAME(fk.referenced_object_id)
        AS targetTable,

    COL_NAME(
        fkc.referenced_object_id,
        fkc.referenced_column_id
    ) AS targetColumn,

    fkc.constraint_column_id,

    fk.delete_referential_action_desc,
    fk.update_referential_action_desc,

    fk.is_disabled,
    fk.is_not_trusted

FROM sys.foreign_keys AS fk

INNER JOIN sys.foreign_key_columns AS fkc
    ON fkc.constraint_object_id = fk.object_id

ORDER BY
    sourceSchema,
    sourceTable,
    foreignKeyName,
    fkc.constraint_column_id;


------------------------------------------------------
-- 09. CHECK CONSTRAINTS
------------------------------------------------------

PRINT '09. CHECK CONSTRAINTS';

SELECT
    OBJECT_SCHEMA_NAME(parent_object_id)
        AS schemaName,

    OBJECT_NAME(parent_object_id)
        AS tableName,

    name AS constraintName,
    definition,
    is_disabled,
    is_not_trusted

FROM sys.check_constraints

ORDER BY schemaName, tableName, constraintName;


------------------------------------------------------
-- 10. DEFAULT CONSTRAINTS
------------------------------------------------------

PRINT '10. DEFAULT CONSTRAINTS';

SELECT
    OBJECT_SCHEMA_NAME(parent_object_id)
        AS schemaName,

    OBJECT_NAME(parent_object_id)
        AS tableName,

    COL_NAME(parent_object_id, parent_column_id)
        AS columnName,

    name AS constraintName,
    definition

FROM sys.default_constraints

ORDER BY schemaName, tableName, columnName;


------------------------------------------------------
-- 11. INDEXES
------------------------------------------------------

PRINT '11. INDEXES';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,

    i.name AS indexName,
    i.type_desc AS indexType,

    i.is_unique,
    i.is_primary_key,
    i.is_unique_constraint,
    i.is_disabled,

    i.has_filter,
    i.filter_definition,

    c.name AS columnName,
    ic.key_ordinal,
    ic.index_column_id,
    ic.is_descending_key,
    ic.is_included_column,

    i.fill_factor

FROM sys.indexes AS i

INNER JOIN sys.objects AS o
    ON o.object_id = i.object_id

LEFT JOIN sys.index_columns AS ic
    ON ic.object_id = i.object_id
   AND ic.index_id = i.index_id

LEFT JOIN sys.columns AS c
    ON c.object_id = ic.object_id
   AND c.column_id = ic.column_id

WHERE o.is_ms_shipped = 0
  AND i.index_id > 0

ORDER BY
    schemaName,
    objectName,
    indexName,
    ic.index_column_id;


------------------------------------------------------
-- 12. PROCEDURES, VIEWS, TRIGGERS AND FUNCTIONS
------------------------------------------------------

PRINT '12. SQL MODULES';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,
    o.type_desc AS objectType,

    m.uses_ansi_nulls,
    m.uses_quoted_identifier,
    m.is_schema_bound,
    m.execute_as_principal_id,

    DATALENGTH(m.definition) AS definitionBytes

FROM sys.sql_modules AS m

INNER JOIN sys.objects AS o
    ON o.object_id = m.object_id

WHERE o.is_ms_shipped = 0

ORDER BY schemaName, objectType, objectName;


------------------------------------------------------
-- 13. FULL SQL MODULE DEFINITIONS
--
-- Definitions are split into chunks to reduce the
-- risk of truncation during export from SSMS.
-- Concatenate chunks in chunkNumber order.
------------------------------------------------------

PRINT '13. FULL SQL MODULE DEFINITIONS';

;WITH ModuleDefinitions AS
(
    SELECT
        o.object_id,

        SCHEMA_NAME(o.schema_id) AS schemaName,
        o.name AS objectName,
        o.type_desc AS objectType,

        m.definition

    FROM sys.sql_modules AS m

    INNER JOIN sys.objects AS o
        ON o.object_id = m.object_id

    WHERE o.is_ms_shipped = 0
),
DefinitionChunks AS
(
    SELECT
        object_id,
        schemaName,
        objectName,
        objectType,
        definition,

        CAST(1 AS INT) AS chunkNumber

    FROM ModuleDefinitions

    UNION ALL

    SELECT
        object_id,
        schemaName,
        objectName,
        objectType,
        definition,

        chunkNumber + 1

    FROM DefinitionChunks

    WHERE chunkNumber * 2000 < LEN(definition + N'#') - 1
)
SELECT
    schemaName,
    objectName,
    objectType,
    chunkNumber,

    SUBSTRING(
        definition,
        (chunkNumber - 1) * 2000 + 1,
        2000
    ) AS definitionChunk

FROM DefinitionChunks

ORDER BY
    schemaName,
    objectType,
    objectName,
    chunkNumber

OPTION (MAXRECURSION 0);


------------------------------------------------------
-- 14. PROCEDURE AND FUNCTION PARAMETERS
------------------------------------------------------

PRINT '14. MODULE PARAMETERS';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,

    p.parameter_id,
    p.name AS parameterName,

    TYPE_NAME(p.user_type_id) AS dataType,

    p.max_length,
    p.precision,
    p.scale,

    p.is_output,
    p.is_readonly,
    p.has_default_value,
    p.default_value

FROM sys.parameters AS p

INNER JOIN sys.objects AS o
    ON o.object_id = p.object_id

WHERE o.is_ms_shipped = 0

ORDER BY
    schemaName,
    objectName,
    p.parameter_id;


------------------------------------------------------
-- 15. TRIGGER CONFIGURATION
------------------------------------------------------

PRINT '15. TRIGGER CONFIGURATION';

SELECT
    t.name AS triggerName,
    OBJECT_SCHEMA_NAME(t.parent_id) AS parentSchema,
    OBJECT_NAME(t.parent_id) AS parentObject,

    t.is_disabled,
    t.is_instead_of_trigger,
    e.type_desc AS triggerEvent

FROM sys.triggers AS t

LEFT JOIN sys.trigger_events AS e
    ON e.object_id = t.object_id

WHERE t.is_ms_shipped = 0

ORDER BY
    triggerName,
    triggerEvent;


------------------------------------------------------
-- 16. SQL OBJECT DEPENDENCIES
------------------------------------------------------

PRINT '16. SQL OBJECT DEPENDENCIES';

SELECT
    OBJECT_SCHEMA_NAME(d.referencing_id)
        AS referencingSchema,

    OBJECT_NAME(d.referencing_id)
        AS referencingObject,

    o.type_desc AS referencingType,

    COL_NAME(d.referencing_id, d.referencing_minor_id)
        AS referencingColumn,

    d.referenced_server_name,
    d.referenced_database_name,

    COALESCE(
        d.referenced_schema_name,
        OBJECT_SCHEMA_NAME(d.referenced_id)
    ) AS referencedSchema,

    d.referenced_entity_name,
    d.referenced_id,
    d.referenced_minor_id,

    COL_NAME(d.referenced_id, d.referenced_minor_id)
        AS referencedColumn,

    d.is_schema_bound_reference,
    d.is_caller_dependent,
    d.is_ambiguous

FROM sys.sql_expression_dependencies AS d

INNER JOIN sys.objects AS o
    ON o.object_id = d.referencing_id

WHERE o.is_ms_shipped = 0

ORDER BY
    referencingSchema,
    referencingObject,
    referencedSchema,
    d.referenced_entity_name;


------------------------------------------------------
-- 17. DATABASE PRINCIPALS
------------------------------------------------------

PRINT '17. DATABASE PRINCIPALS';

SELECT
    name AS principalName,
    type_desc,
    authentication_type_desc,
    default_schema_name
FROM sys.database_principals
WHERE type IN ('S', 'U', 'G', 'R', 'E', 'X')
  AND name NOT IN
  (
      'guest',
      'INFORMATION_SCHEMA',
      'sys'
  )
ORDER BY type_desc, principalName;


------------------------------------------------------
-- 18. DATABASE ROLE MEMBERSHIP
------------------------------------------------------

PRINT '18. DATABASE ROLE MEMBERSHIP';

SELECT
    r.name AS roleName,
    m.name AS memberName
FROM sys.database_role_members AS drm

INNER JOIN sys.database_principals AS r
    ON r.principal_id = drm.role_principal_id

INNER JOIN sys.database_principals AS m
    ON m.principal_id = drm.member_principal_id

ORDER BY roleName, memberName;


------------------------------------------------------
-- 19. EXPLICIT DATABASE PERMISSIONS
------------------------------------------------------

PRINT '19. EXPLICIT DATABASE PERMISSIONS';

SELECT
    p.name AS principalName,

    dp.state_desc,
    dp.permission_name,
    dp.class_desc,

    CASE
        WHEN dp.class = 0
            THEN DB_NAME()

        WHEN dp.class = 1
            THEN OBJECT_SCHEMA_NAME(dp.major_id)
                 + N'.'
                 + OBJECT_NAME(dp.major_id)

        WHEN dp.class = 3
            THEN SCHEMA_NAME(dp.major_id)

        ELSE CONVERT(NVARCHAR(30), dp.major_id)

    END AS targetObject,

    CASE
        WHEN dp.class = 1
            THEN COL_NAME(dp.major_id, dp.minor_id)
    END AS targetColumn

FROM sys.database_permissions AS dp

INNER JOIN sys.database_principals AS p
    ON p.principal_id = dp.grantee_principal_id

WHERE
    dp.class <> 1

    OR EXISTS
    (
        SELECT 1
        FROM sys.objects AS o
        WHERE o.object_id = dp.major_id
          AND o.is_ms_shipped = 0
    )

ORDER BY
    principalName,
    targetObject,
    dp.permission_name,
    targetColumn;


------------------------------------------------------
-- 20. OBJECT AND COLUMN DOCUMENTATION
------------------------------------------------------

PRINT '20. OBJECT AND COLUMN DOCUMENTATION';

SELECT
    SCHEMA_NAME(o.schema_id) AS schemaName,
    o.name AS objectName,
    o.type_desc AS objectType,

    COL_NAME(ep.major_id, ep.minor_id)
        AS columnName,

    ep.name AS propertyName,

    CONVERT(NVARCHAR(MAX), ep.value)
        AS description

FROM sys.extended_properties AS ep

INNER JOIN sys.objects AS o
    ON o.object_id = ep.major_id

WHERE ep.class = 1
  AND o.is_ms_shipped = 0

ORDER BY
    schemaName,
    objectName,
    ep.minor_id,
    ep.name;


------------------------------------------------------
-- 21. REFERENCE DATA
------------------------------------------------------

DECLARE @ReferenceAudit TABLE (tableName SYSNAME, auditStatus VARCHAR(16), errorNumber INT NULL);

PRINT '21.1. OrderStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.OrderStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'OrderStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [orderStatusCode], [statusDescription] FROM dbo.[OrderStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'OrderStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'OrderStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.2. InteractionStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.InteractionStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'InteractionStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [interactionStatusCode], [statusDescription] FROM dbo.[InteractionStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'InteractionStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'InteractionStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.3. DealExecutionStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.DealExecutionStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'DealExecutionStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [dealExecutionStatusCode], [statusDescription] FROM dbo.[DealExecutionStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'DealExecutionStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'DealExecutionStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.4. RequestInitiator';
BEGIN TRY
    IF OBJECT_ID(N'dbo.RequestInitiator', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'RequestInitiator', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [requestInitiatorCode], [initiatorDescription] FROM dbo.[RequestInitiator];';
        INSERT INTO @ReferenceAudit VALUES (N'RequestInitiator', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'RequestInitiator', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.5. AttemptStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.AttemptStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'AttemptStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [attemptStatusCode], [statusDescription] FROM dbo.[AttemptStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'AttemptStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'AttemptStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.6. ChatAccessPolicy';
BEGIN TRY
    IF OBJECT_ID(N'dbo.ChatAccessPolicy', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'ChatAccessPolicy', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [interactionStatusCode], [maxNumberMessages], [policyStatusDescription], [validFrom], [validTo] FROM dbo.[ChatAccessPolicy];';
        INSERT INTO @ReferenceAudit VALUES (N'ChatAccessPolicy', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'ChatAccessPolicy', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.7. PricingPolicy';
BEGIN TRY
    IF OBJECT_ID(N'dbo.PricingPolicy', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'PricingPolicy', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [pricingPolicyId], [commissionRate], [validFrom], [validTo] FROM dbo.[PricingPolicy];';
        INSERT INTO @ReferenceAudit VALUES (N'PricingPolicy', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'PricingPolicy', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.8. VerificationOutcome';
BEGIN TRY
    IF OBJECT_ID(N'dbo.VerificationOutcome', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'VerificationOutcome', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [verificationCode], [outcomeDescription] FROM dbo.[VerificationOutcome];';
        INSERT INTO @ReferenceAudit VALUES (N'VerificationOutcome', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'VerificationOutcome', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.9. VerificationProvider';
BEGIN TRY
    IF OBJECT_ID(N'dbo.VerificationProvider', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'VerificationProvider', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [providerId], [providerCode], [providerName], [createdAtUtc], [isEnabled] FROM dbo.[VerificationProvider];';
        INSERT INTO @ReferenceAudit VALUES (N'VerificationProvider', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'VerificationProvider', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.10. ConnectionStatusCode';
BEGIN TRY
    IF OBJECT_ID(N'dbo.ConnectionStatusCode', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'ConnectionStatusCode', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [connectionCode], [connectionDescription] FROM dbo.[ConnectionStatusCode];';
        INSERT INTO @ReferenceAudit VALUES (N'ConnectionStatusCode', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'ConnectionStatusCode', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.11. DealParticipantSource';
BEGIN TRY
    IF OBJECT_ID(N'dbo.DealParticipantSource', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'DealParticipantSource', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [participantSourceCode], [sourceDescription] FROM dbo.[DealParticipantSource];';
        INSERT INTO @ReferenceAudit VALUES (N'DealParticipantSource', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'DealParticipantSource', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.12. DealParticipantStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.DealParticipantStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'DealParticipantStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [participantStatusCode], [statusDescription] FROM dbo.[DealParticipantStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'DealParticipantStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'DealParticipantStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.13. DealPhoneParticipantStatus';
BEGIN TRY
    IF OBJECT_ID(N'dbo.DealPhoneParticipantStatus', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'DealPhoneParticipantStatus', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [participantStatusCode], [statusDescription] FROM dbo.[DealPhoneParticipantStatus];';
        INSERT INTO @ReferenceAudit VALUES (N'DealPhoneParticipantStatus', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'DealPhoneParticipantStatus', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.14. InteractionParticipantRole';
BEGIN TRY
    IF OBJECT_ID(N'dbo.InteractionParticipantRole', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'InteractionParticipantRole', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [interactionParticipantRoleCode], [roleDescription] FROM dbo.[InteractionParticipantRole];';
        INSERT INTO @ReferenceAudit VALUES (N'InteractionParticipantRole', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'InteractionParticipantRole', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.15. ParticipantRole';
BEGIN TRY
    IF OBJECT_ID(N'dbo.ParticipantRole', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'ParticipantRole', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [participantRoleCode], [participantDescription] FROM dbo.[ParticipantRole];';
        INSERT INTO @ReferenceAudit VALUES (N'ParticipantRole', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'ParticipantRole', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.16. AllowedProposedRole';
BEGIN TRY
    IF OBJECT_ID(N'dbo.AllowedProposedRole', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'AllowedProposedRole', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [proposerCode], [proposerDescription] FROM dbo.[AllowedProposedRole];';
        INSERT INTO @ReferenceAudit VALUES (N'AllowedProposedRole', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'AllowedProposedRole', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.17. DealEditableFields';
BEGIN TRY
    IF OBJECT_ID(N'dbo.DealEditableFields', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'DealEditableFields', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [fieldCode], [deal_object_id], [deal_column_id], [deal_field_name], [deal_field_type_id], [proposerCode] FROM dbo.[DealEditableFields];';
        INSERT INTO @ReferenceAudit VALUES (N'DealEditableFields', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'DealEditableFields', 'ERROR', ERROR_NUMBER());
END CATCH;

PRINT '21.18. PaymentOperationType';
BEGIN TRY
    IF OBJECT_ID(N'dbo.PaymentOperationType', 'U') IS NULL
        INSERT INTO @ReferenceAudit VALUES (N'PaymentOperationType', 'MISSING', NULL);
    ELSE
    BEGIN
        EXEC sys.sp_executesql N'SELECT [operationCode], [operationDescription], [nextOperationCode] FROM dbo.[PaymentOperationType];';
        INSERT INTO @ReferenceAudit VALUES (N'PaymentOperationType', 'OK', NULL);
    END;
END TRY
BEGIN CATCH
    INSERT INTO @ReferenceAudit VALUES (N'PaymentOperationType', 'ERROR', ERROR_NUMBER());
END CATCH;

SELECT * FROM @ReferenceAudit ORDER BY tableName;

------------------------------------------------------
-- 22. DATABASE INTEGRITY SUMMARY
------------------------------------------------------

PRINT '22. DATABASE INTEGRITY SUMMARY';

SELECT

    (
        SELECT COUNT(*)
        FROM sys.tables
        WHERE is_ms_shipped = 0
          AND temporal_type <> 1
    ) AS primaryTables,

    (
        SELECT COUNT(*)
        FROM sys.tables
        WHERE temporal_type = 1
    ) AS historyTables,

    (
        SELECT COUNT(*)
        FROM sys.procedures
        WHERE is_ms_shipped = 0
    ) AS storedProcedures,

    (
        SELECT COUNT(*)
        FROM sys.views
        WHERE is_ms_shipped = 0
    ) AS views,

    (
        SELECT COUNT(*)
        FROM sys.triggers
        WHERE is_ms_shipped = 0
    ) AS triggers,

    (
        SELECT COUNT(*)
        FROM sys.foreign_keys
    ) AS foreignKeys,

    (
        SELECT COUNT(*)
        FROM sys.foreign_keys
        WHERE is_disabled = 1
           OR is_not_trusted = 1
    ) AS problematicForeignKeys,

    (
        SELECT COUNT(*)
        FROM sys.check_constraints
        WHERE is_disabled = 1
           OR is_not_trusted = 1
    ) AS problematicCheckConstraints,

    (
        SELECT COUNT(*)
        FROM sys.triggers
        WHERE is_ms_shipped = 0
          AND is_disabled = 1
    ) AS disabledTriggers,

    (
        SELECT COUNT(*)
        FROM sys.sql_modules AS m
        INNER JOIN sys.objects AS o
            ON o.object_id = m.object_id
        WHERE o.is_ms_shipped = 0
          AND m.definition IS NULL
    ) AS unavailableModuleDefinitions;


------------------------------------------------------
-- 23. ADDITIONAL STRUCTURAL METADATA
------------------------------------------------------
PRINT '23. ADDITIONAL STRUCTURAL METADATA';

SELECT s.name AS schemaName, USER_NAME(s.principal_id) AS ownerName
FROM sys.schemas AS s
ORDER BY s.name;

SELECT SCHEMA_NAME(t.schema_id) AS schemaName, t.name AS typeName,
       TYPE_NAME(t.system_type_id) AS systemTypeName,
       t.max_length, t.precision, t.scale, t.is_nullable,
       t.is_table_type, t.is_assembly_type
FROM sys.types AS t
WHERE t.is_user_defined = 1
ORDER BY schemaName, typeName;

SELECT OBJECT_SCHEMA_NAME(s.object_id) AS schemaName, s.name AS synonymName,
       s.base_object_name
FROM sys.synonyms AS s
ORDER BY schemaName, synonymName;

SELECT SCHEMA_NAME(s.schema_id) AS schemaName, s.name AS sequenceName,
       TYPE_NAME(s.user_type_id) AS dataType, s.start_value,
       s.increment, s.minimum_value, s.maximum_value,
       s.is_cycling, s.is_cached, s.cache_size, s.is_exhausted
FROM sys.sequences AS s
ORDER BY schemaName, sequenceName;

SELECT OBJECT_SCHEMA_NAME(i.object_id) AS schemaName,
       OBJECT_NAME(i.object_id) AS tableName,
       i.name AS indexName, i.spatial_index_type_desc,
       t.tessellation_scheme, t.cells_per_object,
       t.bounding_box_xmin, t.bounding_box_ymin,
       t.bounding_box_xmax, t.bounding_box_ymax
FROM sys.spatial_indexes AS i
LEFT JOIN sys.spatial_index_tessellations AS t
    ON t.object_id = i.object_id AND t.index_id = i.index_id
ORDER BY schemaName, tableName, indexName;

SELECT OBJECT_SCHEMA_NAME(t.object_id) AS schemaName,
       t.name AS tableName, t.is_memory_optimized, t.durability_desc,
       t.lock_escalation_desc,
       i.name AS indexName, p.partition_number, p.data_compression_desc
FROM sys.tables AS t
JOIN sys.partitions AS p ON p.object_id = t.object_id
LEFT JOIN sys.indexes AS i ON i.object_id = p.object_id AND i.index_id = p.index_id
WHERE t.is_ms_shipped = 0
ORDER BY schemaName, tableName, indexName, p.partition_number;

------------------------------------------------------
-- 24. EXPECTED SPRINT OBJECT INVENTORY
-- Presence only; not an assertion of functional validity.
------------------------------------------------------
PRINT '24. EXPECTED SPRINT OBJECT INVENTORY';
DECLARE @ExpectedObjects TABLE (objectName NVARCHAR(257), objectType CHAR(2), expectedPresent BIT);
INSERT INTO @ExpectedObjects VALUES
    (N'dbo.AcceptCollaborativeDeal', 'P', 1),
    (N'dbo.AcceptInteractionContext', 'P', 1),
    (N'dbo.CloseInteractionContext', 'P', 1),
    (N'dbo.CompleteCollaborativeDeal', 'P', 1),
    (N'dbo.ConfirmDealDelivery', 'P', 1),
    (N'dbo.ConfirmDealHandover', 'P', 1),
    (N'dbo.CreateDelivererOrder', 'P', 1),
    (N'dbo.CreateDeliveryRequesterOrder', 'P', 1),
    (N'dbo.CreateInteractionContext', 'P', 1),
    (N'dbo.CreatePaymentOperationAttempt', 'P', 1),
    (N'dbo.FailCollaborativeDeal', 'P', 1),
    (N'dbo.GetDealDeliverySecretForVerification', 'P', 1),
    (N'dbo.GetNextDealPaymentOperation', 'P', 1),
    (N'dbo.ProposeDealRevision', 'P', 1),
    (N'dbo.RejectInteractionContext', 'P', 1),
    (N'dbo.SelectDealPaymentMethod', 'P', 1),
    (N'dbo.SendUserMessage', 'P', 1),
    (N'dbo.SetDelivererOrderStatus', 'P', 1),
    (N'dbo.SetDeliveryRequesterOrderStatus', 'P', 1),
    (N'dbo.ConfirmUserPhoneNumber', 'P', 1),
    (N'dbo.FindUserByConfirmedPhoneNumber', 'P', 1),
    (N'dbo.CreateTrustedConnectionRequest', 'P', 1),
    (N'dbo.RespondTrustedConnectionRequest', 'P', 1),
    (N'dbo.TerminateTrustedConnection', 'P', 1),
    (N'dbo.GetUserTrustedConnections', 'P', 1),
    (N'dbo.CreateDealParticipant', 'P', 1),
    (N'dbo.RespondDealPhoneParticipant', 'P', 1),
    (N'dbo.CreateReviewToUser', 'P', 1),
    (N'dbo.SearchCompatibleOrders', 'P', 1),
    (N'dbo.AcquireInteractionIntentLocks', 'P', 1),
    (N'dbo.ConfirmDealDeliveryStage', 'P', 1),
    (N'dbo.AcquireTrustedConnectionPairLock', 'P', 1),
    (N'dbo.AssertTrustedConnectionUsersEligible', 'P', 1),
    (N'dbo.vTrustedConnectionDetails', 'V', 1),
    (N'dbo.vDealPhoneParticipantDetails', 'V', 1),
    (N'dbo.vDealParticipantDetails', 'V', 1),
    (N'dbo.vInteractionParticipant', 'V', 1),
    (N'dbo.vDealDeliveryState', 'V', 1),
    (N'dbo.vDealSelectedPaymentMethod', 'V', 1),
    (N'dbo.vDealPaymentState', 'V', 1),
    (N'dbo.vDealRevisionDetails', 'V', 1),
    (N'dbo.vCollaborativeDealDetails', 'V', 1),
    (N'dbo.vDelivererIntentDetails', 'V', 1),
    (N'dbo.vDeliveryRequesterIntentDetails', 'V', 1),
    (N'dbo.vInteractionContextDetails', 'V', 1),
    (N'dbo.vDealReviewEligibility', 'V', 1),
    (N'dbo.vUserReviewDetails', 'V', 1),
    (N'dbo.vUserRoleRating', 'V', 1),
    (N'dbo.vUserVerificationStatus', 'V', 1),
    (N'dbo.vUserPublicProfile', 'V', 1),
    (N'dbo.vUserInteractionActivity', 'V', 1),
    (N'dbo.vUserDealActivity', 'V', 1),
    (N'dbo.vUserActivityStatistics', 'V', 1),
    (N'dbo.vUserGeographicActivity', 'V', 1),
    (N'dbo.vUserOrderHistory', 'V', 1),
    (N'dbo.vDelivererPublicOrderDetails', 'V', 1),
    (N'dbo.vDeliveryRequesterPublicOrderDetails', 'V', 1),
    (N'dbo.vUserPaymentMethodDetails', 'V', 1),
    (N'dbo.vDealPaymentReversalDetails', 'V', 1),
    (N'dbo.vDealRepeatedPaymentOperations', 'V', 1),
    (N'dbo.TR_DelivererIntent_ImmutableFinalStates', 'TR', 1),
    (N'dbo.TR_DeliveryRequesterIntent_ImmutableFinalStates', 'TR', 1),
    (N'dbo.TR_UserAccount_CreateUserSettings', 'TR', 1),
    (N'dbo.TR_CollaborativeDeal_ActiveTrustedConnections', 'TR', 1),
    (N'dbo.TR_CollaborativeDeal_RequesterParticipant', 'TR', 1),
    (N'dbo.AllowedProposedRole', 'U', 1),
    (N'dbo.AttemptStatus', 'U', 1),
    (N'dbo.ChatAccessPolicy', 'U', 1),
    (N'dbo.ChatAccessPolicyHistory', 'U', 1),
    (N'dbo.CollaborativeDeal', 'U', 1),
    (N'dbo.ConnectionStatusCode', 'U', 1),
    (N'dbo.DealEditableFields', 'U', 1),
    (N'dbo.DealExecutionStatus', 'U', 1),
    (N'dbo.DealNegotiation', 'U', 1),
    (N'dbo.DealParticipant', 'U', 1),
    (N'dbo.DealParticipantSource', 'U', 1),
    (N'dbo.DealParticipantStatus', 'U', 1),
    (N'dbo.DealPhoneParticipant', 'U', 1),
    (N'dbo.DealPhoneParticipantStatus', 'U', 1),
    (N'dbo.DealRevision', 'U', 1),
    (N'dbo.DealRevisionChange', 'U', 1),
    (N'dbo.Deliverer', 'U', 1),
    (N'dbo.DelivererIntent', 'U', 1),
    (N'dbo.DelivererIntentHistory', 'U', 1),
    (N'dbo.DeliveryRequester', 'U', 1),
    (N'dbo.DeliveryRequesterIntent', 'U', 1),
    (N'dbo.DeliveryRequesterIntentHistory', 'U', 1),
    (N'dbo.DeliveryRequesterShipment', 'U', 1),
    (N'dbo.DeliveryRequesterShipmentHistory', 'U', 1),
    (N'dbo.DeliverySecret', 'U', 1),
    (N'dbo.IDCardData', 'U', 1),
    (N'dbo.IdentityVerification', 'U', 1),
    (N'dbo.InteractionContext', 'U', 1),
    (N'dbo.InteractionParticipantRole', 'U', 1),
    (N'dbo.InteractionStatus', 'U', 1),
    (N'dbo.MerchantAccount', 'U', 1),
    (N'dbo.OrderStatus', 'U', 1),
    (N'dbo.ParticipantRole', 'U', 1),
    (N'dbo.PasswordCredential', 'U', 1),
    (N'dbo.PaymentOperationType', 'U', 1),
    (N'dbo.PricingPolicy', 'U', 1),
    (N'dbo.PricingPolicyHistory', 'U', 1),
    (N'dbo.RequestInitiator', 'U', 1),
    (N'dbo.ReviewToUser', 'U', 1),
    (N'dbo.SelectedPaymentMethod', 'U', 1),
    (N'dbo.TrustedConnection', 'U', 1),
    (N'dbo.TrustedConnectionRequest', 'U', 1),
    (N'dbo.UserAccount', 'U', 1),
    (N'dbo.UserMessage', 'U', 1),
    (N'dbo.UserPaymentMethod', 'U', 1),
    (N'dbo.UserSettings', 'U', 1),
    (N'dbo.ValidatedDocument', 'U', 1),
    (N'dbo.VerificationOutcome', 'U', 1),
    (N'dbo.VerificationProvider', 'U', 1),
    (N'dbo.WFPOperationAttempt', 'U', 1),
    (N'dbo.CreateCollaborativeDeal', 'P', 0),
    (N'dbo.UpdateCollaborativeDealDraft', 'P', 0);

SELECT e.objectName, e.objectType, e.expectedPresent,
       CONVERT(BIT, CASE WHEN o.object_id IS NULL THEN 0 ELSE 1 END) AS actualPresent,
       tr.is_disabled AS triggerDisabled,
       o.modify_date,
       CASE WHEN e.expectedPresent = 0 AND o.object_id IS NULL THEN 'PASS'
            WHEN e.expectedPresent = 1 AND o.object_id IS NOT NULL
                 AND ISNULL(tr.is_disabled, 0) = 0 THEN 'PASS'
            ELSE 'FAIL' END AS inventoryCheck
FROM @ExpectedObjects AS e
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(e.objectName, e.objectType)
LEFT JOIN sys.triggers AS tr ON tr.object_id = o.object_id
ORDER BY e.objectType, e.objectName;

------------------------------------------------------
-- 25. EFFECTIVE BACKEND PERMISSIONS (ALL OBJECTS/COLUMNS)
------------------------------------------------------
PRINT '25. EFFECTIVE BACKEND PERMISSIONS';
DECLARE @AuditObjects TABLE (objectId INT PRIMARY KEY, schemaName SYSNAME, objectName SYSNAME, qualifiedName NVARCHAR(517), objectType CHAR(2));
INSERT INTO @AuditObjects
SELECT o.object_id, SCHEMA_NAME(o.schema_id), o.name,
       QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name), o.type
FROM sys.objects AS o
WHERE o.is_ms_shipped = 0 AND o.type IN ('U','V','P','PC','FN','IF','TF','FS','FT');

DECLARE @AuditColumns TABLE (objectId INT, columnId INT, columnName SYSNAME, qualifiedName NVARCHAR(517), PRIMARY KEY(objectId,columnId));
INSERT INTO @AuditColumns
SELECT c.object_id, c.column_id, c.name, o.qualifiedName
FROM sys.columns AS c JOIN @AuditObjects AS o ON o.objectId = c.object_id
WHERE o.objectType IN ('U','V');

DECLARE @ObjectRights TABLE (objectId INT PRIMARY KEY, canSelect INT, canInsert INT, canUpdate INT, canDelete INT, canExecute INT, canAlter INT, canControl INT, canViewDefinition INT);
DECLARE @ColumnRights TABLE (objectId INT, columnId INT, canSelect INT, canUpdate INT, canReferences INT, PRIMARY KEY(objectId,columnId));
DECLARE @PermissionAuditStatus VARCHAR(20) = 'NOT_RUN', @PermissionAuditError INT = NULL;
DECLARE @Impersonating BIT = 0;
IF DATABASE_PRINCIPAL_ID(N'passby_backend') IS NULL
    SET @PermissionAuditStatus = 'MISSING_PRINCIPAL';
ELSE
BEGIN TRY
    EXECUTE AS USER = 'passby_backend';
    SET @Impersonating = 1;
    INSERT INTO @ObjectRights
    SELECT objectId,
        CASE WHEN objectType IN ('U','V','IF','TF','FT') THEN HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','SELECT') END,
        CASE WHEN objectType IN ('U','V') THEN HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','INSERT') END,
        CASE WHEN objectType IN ('U','V') THEN HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','UPDATE') END,
        CASE WHEN objectType IN ('U','V') THEN HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','DELETE') END,
        CASE WHEN objectType IN ('P','PC','FN','FS') THEN HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','EXECUTE') END,
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','ALTER'),
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','CONTROL'),
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','VIEW DEFINITION')
    FROM @AuditObjects;

    INSERT INTO @ColumnRights
    SELECT objectId, columnId,
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','SELECT',columnName,'COLUMN'),
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','UPDATE',columnName,'COLUMN'),
        HAS_PERMS_BY_NAME(qualifiedName,'OBJECT','REFERENCES',columnName,'COLUMN')
    FROM @AuditColumns;
    REVERT;
    SET @Impersonating = 0;
    SET @PermissionAuditStatus = 'OK';
END TRY
BEGIN CATCH
    SET @PermissionAuditError = ERROR_NUMBER();
    IF @Impersonating = 1 REVERT;
    SET @PermissionAuditStatus = 'ERROR';
END CATCH;

SELECT @PermissionAuditStatus AS permissionAuditStatus,
       @PermissionAuditError AS errorNumber,
       N'passby_backend' AS auditedPrincipal;

SELECT o.schemaName, o.objectName, o.objectType,
       r.canSelect, r.canInsert, r.canUpdate, r.canDelete, r.canExecute,
       r.canAlter, r.canControl, r.canViewDefinition
FROM @AuditObjects AS o LEFT JOIN @ObjectRights AS r ON r.objectId = o.objectId
ORDER BY o.schemaName, o.objectName;

SELECT o.schemaName, o.objectName, c.columnId, c.columnName,
       r.canSelect, r.canUpdate, r.canReferences
FROM @AuditColumns AS c
JOIN @AuditObjects AS o ON o.objectId = c.objectId
LEFT JOIN @ColumnRights AS r ON r.objectId = c.objectId AND r.columnId = c.columnId
ORDER BY o.schemaName, o.objectName, c.columnId;

-- Primary and foreign key column protection (distinct columns).
;WITH KeyColumns AS
(
    SELECT k.parent_object_id AS objectId, i.column_id AS columnId
    FROM sys.key_constraints AS k
    JOIN sys.index_columns AS i ON i.object_id = k.parent_object_id AND i.index_id = k.unique_index_id
    WHERE k.type = 'PK' AND i.key_ordinal > 0
    UNION
    SELECT parent_object_id, parent_column_id FROM sys.foreign_key_columns
)
SELECT COUNT_BIG(*) AS distinctKeyColumns,
       COUNT_BIG(CASE WHEN r.canUpdate = 1 THEN 1 END) AS writableKeyColumns,
       COUNT_BIG(CASE WHEN r.canUpdate IS NULL THEN 1 END) AS unknownKeyColumns,
       CASE WHEN COUNT_BIG(*) > 0 AND COUNT_BIG(CASE WHEN r.canUpdate = 1 OR r.canUpdate IS NULL THEN 1 END) = 0
            THEN 'PASS' ELSE 'FAIL' END AS keyProtectionCheck
FROM KeyColumns AS k
LEFT JOIN @ColumnRights AS r ON r.objectId = k.objectId AND r.columnId = k.columnId;

DECLARE @ExpectedProcedureRights TABLE (objectName NVARCHAR(257), expectedExecute INT);
INSERT INTO @ExpectedProcedureRights VALUES
    (N'dbo.AcceptCollaborativeDeal', 1),
    (N'dbo.AcceptInteractionContext', 1),
    (N'dbo.CloseInteractionContext', 1),
    (N'dbo.CompleteCollaborativeDeal', 1),
    (N'dbo.ConfirmDealDelivery', 1),
    (N'dbo.ConfirmDealHandover', 1),
    (N'dbo.CreateDelivererOrder', 1),
    (N'dbo.CreateDeliveryRequesterOrder', 1),
    (N'dbo.CreateInteractionContext', 1),
    (N'dbo.CreatePaymentOperationAttempt', 1),
    (N'dbo.FailCollaborativeDeal', 1),
    (N'dbo.GetDealDeliverySecretForVerification', 1),
    (N'dbo.GetNextDealPaymentOperation', 1),
    (N'dbo.ProposeDealRevision', 1),
    (N'dbo.RejectInteractionContext', 1),
    (N'dbo.SelectDealPaymentMethod', 1),
    (N'dbo.SendUserMessage', 1),
    (N'dbo.SetDelivererOrderStatus', 1),
    (N'dbo.SetDeliveryRequesterOrderStatus', 1),
    (N'dbo.ConfirmUserPhoneNumber', 1),
    (N'dbo.FindUserByConfirmedPhoneNumber', 1),
    (N'dbo.CreateTrustedConnectionRequest', 1),
    (N'dbo.RespondTrustedConnectionRequest', 1),
    (N'dbo.TerminateTrustedConnection', 1),
    (N'dbo.GetUserTrustedConnections', 1),
    (N'dbo.CreateDealParticipant', 1),
    (N'dbo.RespondDealPhoneParticipant', 1),
    (N'dbo.CreateReviewToUser', 1),
    (N'dbo.SearchCompatibleOrders', 1),
    (N'dbo.AcquireInteractionIntentLocks', 0),
    (N'dbo.ConfirmDealDeliveryStage', 0),
    (N'dbo.AcquireTrustedConnectionPairLock', 0),
    (N'dbo.AssertTrustedConnectionUsersEligible', 0);
SELECT e.objectName, e.expectedExecute, r.canExecute AS actualExecute,
       CASE WHEN r.canExecute = e.expectedExecute THEN 'PASS'
            WHEN r.canExecute IS NULL THEN 'UNKNOWN_OR_MISSING'
            ELSE 'FAIL' END AS executeCheck
FROM @ExpectedProcedureRights AS e
LEFT JOIN @ObjectRights AS r ON r.objectId = OBJECT_ID(e.objectName, 'P')
ORDER BY e.objectName;

------------------------------------------------------
-- 26. READ-ONLY BUSINESS STATE SNAPSHOT (AGGREGATES)
-- Query errors are visible; zero rows do not imply test coverage.
------------------------------------------------------
PRINT '26. BUSINESS STATE SNAPSHOT';
DECLARE @StateQueries TABLE (queryId INT IDENTITY(1,1), sourceName NVARCHAR(257), statusColumn SYSNAME);
INSERT INTO @StateQueries(sourceName,statusColumn) VALUES
    (N'dbo.DelivererIntent', N'orderStatusCode'),
    (N'dbo.DeliveryRequesterIntent', N'orderStatusCode'),
    (N'dbo.InteractionContext', N'interactionStatusCode'),
    (N'dbo.vCollaborativeDealDetails', N'dealExecutionStatusCode'),
    (N'dbo.vTrustedConnectionDetails', N'connectionCode'),
    (N'dbo.vDealPhoneParticipantDetails', N'participantStatusCode'),
    (N'dbo.vUserVerificationStatus', N'verificationStatusCode'),
    (N'dbo.WFPOperationAttempt', N'operationCode'),
    (N'dbo.WFPOperationAttempt', N'attemptStatusCode'),
    (N'dbo.vUserOrderHistory', N'orderHistoryStatusCode');
DECLARE @StateResults TABLE (statusCode NVARCHAR(128) NULL, [rowCount] BIGINT);
DECLARE @StateOutput TABLE (sourceName NVARCHAR(257), statusColumn SYSNAME, statusCode NVARCHAR(128) NULL, [rowCount] BIGINT NULL, auditStatus VARCHAR(16), errorNumber INT NULL);
DECLARE @QueryId INT = 1, @SourceName NVARCHAR(257), @StatusColumn SYSNAME, @AuditSql NVARCHAR(MAX);
WHILE @QueryId <= (SELECT MAX(queryId) FROM @StateQueries)
BEGIN
    SELECT @SourceName = sourceName, @StatusColumn = statusColumn FROM @StateQueries WHERE queryId = @QueryId;
    DELETE FROM @StateResults;
    IF OBJECT_ID(@SourceName) IS NULL
        INSERT INTO @StateOutput VALUES (@SourceName,@StatusColumn,NULL,NULL,'MISSING',NULL);
    ELSE
    BEGIN TRY
        SET @AuditSql = N'SELECT CONVERT(nvarchar(128),' + QUOTENAME(@StatusColumn) + N'), COUNT_BIG(*) FROM '
            + QUOTENAME(PARSENAME(@SourceName,2)) + N'.' + QUOTENAME(PARSENAME(@SourceName,1))
            + N' GROUP BY ' + QUOTENAME(@StatusColumn) + N';';
        INSERT INTO @StateResults EXEC sys.sp_executesql @AuditSql;
        IF EXISTS (SELECT 1 FROM @StateResults)
            INSERT INTO @StateOutput SELECT @SourceName,@StatusColumn,statusCode,[rowCount],'OK',NULL FROM @StateResults;
        ELSE
            INSERT INTO @StateOutput VALUES (@SourceName,@StatusColumn,NULL,0,'EMPTY',NULL);
    END TRY
    BEGIN CATCH
        INSERT INTO @StateOutput VALUES (@SourceName,@StatusColumn,NULL,NULL,'ERROR',ERROR_NUMBER());
    END CATCH;
    SET @QueryId += 1;
END;
SELECT * FROM @StateOutput ORDER BY sourceName,statusColumn,statusCode;

-- Aggregate diagnostic counts only; no IDs, coordinates or financial amounts.
DECLARE @Diagnostics TABLE (checkId INT IDENTITY(1,1), metricName SYSNAME, sourceName NVARCHAR(257), queryText NVARCHAR(MAX));
INSERT INTO @Diagnostics(metricName,sourceName,queryText) VALUES
    (N'AccountsWithoutSettings',N'dbo.UserAccount',N'SELECT @n=COUNT_BIG(*) FROM dbo.UserAccount u WHERE NOT EXISTS (SELECT 1 FROM dbo.UserSettings s WHERE s.userId=u.userId);'),
    (N'DealInconsistency',N'dbo.vCollaborativeDealDetails',N'SELECT @n=COUNT_BIG(*) FROM dbo.vCollaborativeDealDetails WHERE hasDealInconsistency=1;'),
    (N'PaymentInconsistency',N'dbo.vDealPaymentState',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDealPaymentState WHERE hasPaymentInconsistency=1;'),
    (N'PaymentOutcomeUncertain',N'dbo.vDealPaymentState',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDealPaymentState WHERE isPaymentOutcomeUncertain=1;'),
    (N'RepeatedReportedPaymentSuccessGroups',N'dbo.vDealRepeatedPaymentOperations',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDealRepeatedPaymentOperations;'),
    (N'ReversalContextOrAmountMismatch',N'dbo.vDealPaymentReversalDetails',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDealPaymentReversalDetails WHERE isOriginalAttemptResolved=0 OR isOriginalContextConsistent=0 OR isReversalAmountConsistent=0;'),
    (N'OrderHistoryInconsistency',N'dbo.vUserOrderHistory',N'SELECT @n=COUNT_BIG(*) FROM dbo.vUserOrderHistory WHERE hasOrderHistoryInconsistency=1;'),
    (N'UndefinedTrustedConnectionStatus',N'dbo.vTrustedConnectionDetails',N'SELECT @n=COUNT_BIG(*) FROM dbo.vTrustedConnectionDetails WHERE connectionCode IS NULL;'),
    (N'OverlappingOpenTrustedConnectionPairs',N'dbo.vTrustedConnectionDetails',N'SELECT @n=COUNT_BIG(*) FROM (SELECT CASE WHEN initiatorUserId<receiverUserId THEN initiatorUserId ELSE receiverUserId END AS lo, CASE WHEN initiatorUserId<receiverUserId THEN receiverUserId ELSE initiatorUserId END AS hi FROM dbo.vTrustedConnectionDetails WHERE connectionCode IN (''Pending'',''Active'') GROUP BY CASE WHEN initiatorUserId<receiverUserId THEN initiatorUserId ELSE receiverUserId END,CASE WHEN initiatorUserId<receiverUserId THEN receiverUserId ELSE initiatorUserId END HAVING COUNT_BIG(*)>1) AS pairs;'),
    (N'ConfirmedPhoneWithoutNumber',N'dbo.UserAccount',N'SELECT @n=COUNT_BIG(*) FROM dbo.UserAccount WHERE phoneConfirmedAtUtc IS NOT NULL AND phoneNumber IS NULL;'),
    (N'AvailablePublicCourierOrders',N'dbo.vDelivererPublicOrderDetails',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDelivererPublicOrderDetails;'),
    (N'AvailablePublicRequesterOrders',N'dbo.vDeliveryRequesterPublicOrderDetails',N'SELECT @n=COUNT_BIG(*) FROM dbo.vDeliveryRequesterPublicOrderDetails;'),
    (N'ActivePaymentMethods',N'dbo.UserPaymentMethod',N'SELECT @n=COUNT_BIG(*) FROM dbo.UserPaymentMethod WHERE disabledAtUtc IS NULL;'),
    (N'MerchantAccountCount',N'dbo.MerchantAccount',N'SELECT @n=COUNT_BIG(*) FROM dbo.MerchantAccount;');
DECLARE @DiagnosticOutput TABLE (metricName SYSNAME, sourceName NVARCHAR(257), observedCount BIGINT NULL, auditStatus VARCHAR(16), errorNumber INT NULL);
DECLARE @MetricName SYSNAME, @ObservedCount BIGINT;
SET @QueryId = 1;
WHILE @QueryId <= (SELECT MAX(checkId) FROM @Diagnostics)
BEGIN
    SELECT @MetricName=metricName,@SourceName=sourceName,@AuditSql=queryText FROM @Diagnostics WHERE checkId=@QueryId;
    SET @ObservedCount=NULL;
    IF OBJECT_ID(@SourceName) IS NULL
        INSERT INTO @DiagnosticOutput VALUES (@MetricName,@SourceName,NULL,'MISSING',NULL);
    ELSE
    BEGIN TRY
        EXEC sys.sp_executesql @AuditSql,N'@n bigint OUTPUT',@n=@ObservedCount OUTPUT;
        INSERT INTO @DiagnosticOutput VALUES (@MetricName,@SourceName,@ObservedCount,'OK',NULL);
    END TRY
    BEGIN CATCH
        INSERT INTO @DiagnosticOutput VALUES (@MetricName,@SourceName,NULL,'ERROR',ERROR_NUMBER());
    END CATCH;
    SET @QueryId += 1;
END;
SELECT * FROM @DiagnosticOutput ORDER BY metricName;

------------------------------------------------------
-- 27. AUDIT INTERPRETATION AND LIMITATIONS
------------------------------------------------------
PRINT '27. AUDIT INTERPRETATION AND LIMITATIONS';
SELECT * FROM (VALUES
    (N'SNAPSHOT', N'No transaction-wide snapshot is imposed; concurrent schema or data changes may affect consistency between result sets. Run during a quiet period.'),
    (N'METADATA_VISIBILITY', N'Catalogs show only visible metadata. Run with sufficient rights; missing or encrypted definitions cannot be reconstructed.'),
    (N'PERMISSIONS', N'Effective permissions are evaluated for passby_backend as a database user. NULL is unknown or not applicable. Temporal, ownership chaining and other runtime restrictions are not simulated.'),
    (N'DEPENDENCIES', N'Catalog dependencies may omit dynamic SQL and runtime resolution. Object presence does not prove successful binding or execution.'),
    (N'BUSINESS_DATA', N'Only reference data, counts, and status distributions are exported. Individual account, identity, message, payment and delivery records are not exported.'),
    (N'CONFIDENTIALITY', N'SQL module text and extended properties are exported verbatim; review for accidentally hardcoded secrets before external sharing.'),
    (N'TEST_COVERAGE', N'No application procedure is executed. Empty data and zero diagnostics do not establish correctness; functional, concurrency and integration testing remain separate.'),
    (N'PAYMENT_INTEGRATION', N'Provider calls, external idempotency, and reconciliation are outside this audit. Reported success counts are not proof of actual transfers.'),
    (N'BACKEND_AUTHORIZATION', N'The database principal is shared by the backend; end-user authorization, OTP verification, and QR token validation must also be tested in the application.'),
    (N'EXCLUDED_SCOPE', N'Administrative functions and dead-end resolution are not required by this Sprint 3-4 inventory.')
) AS limitations(limitationCode,description);

------------------------------------------------------
-- 28. AUDIT COMPLETION
------------------------------------------------------
PRINT '28. AUDIT COMPLETION';
SELECT N'DATABASE AUDIT COMPLETED' AS result,
       N'5.0' AS auditVersion,
       DB_NAME() AS databaseName,
       SYSUTCDATETIME() AS completedAtUtc;
