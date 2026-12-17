SET NOCOUNT ON;
IF @@TRANCOUNT<>0 OR (@@OPTIONS & 2)<>0 THROW 57000,N'Use a separate query without an outer or implicit transaction.',1;
IF ISNULL(HAS_PERMS_BY_NAME(DB_NAME(),N'DATABASE',N'VIEW DEFINITION'),0)<>1
 OR USER_ID(N'passby_backend') IS NULL OR ISNULL(HAS_PERMS_BY_NAME(N'passby_backend',N'USER',N'IMPERSONATE'),0)<>1
 THROW 57001,N'Need VIEW DEFINITION and IMPERSONATE on passby_backend.',1;

DECLARE @data TABLE (
 category nvarchar(64) COLLATE Latin1_General_100_BIN2 NOT NULL,
 itemKey nvarchar(1800) COLLATE Latin1_General_100_BIN2 NOT NULL,
 payload nvarchar(max) NOT NULL
);
DECLARE @o TABLE(id int PRIMARY KEY, qn nvarchar(520) COLLATE DATABASE_DEFAULT, kind char(2), ownerName sysname);
INSERT @o
SELECT o.object_id,QUOTENAME(s.name)+N'.'+QUOTENAME(o.name),o.type,USER_NAME(COALESCE(o.principal_id,s.principal_id))
FROM sys.objects o JOIN sys.schemas s ON s.schema_id=o.schema_id
WHERE o.is_ms_shipped=0 AND o.type IN ('U','V','P','FN','IF','TF','TR','PC','FS','FT','TA','SO','SN');
IF EXISTS (SELECT 1 FROM @o WHERE kind IN ('PC','FS','FT','TA'))
 THROW 57002,N'CLR module present. Its executable body cannot be compared as T-SQL.',1;
IF EXISTS (SELECT 1 FROM sys.tables t JOIN @o o ON o.id=t.object_id JOIN sys.security_predicates p ON p.target_object_id=t.object_id
           JOIN sys.security_policies sp ON sp.object_id=p.object_id WHERE sp.is_enabled=1)
 THROW 57003,N'Active row security can hide lookup data. Inspect the additional policy separately.',1;

-- Нейтральні до середовища імена замість ідентифікаторів каталогу.

INSERT @data
SELECT N'Database', N'behavior',
 (SELECT d.collation_name,d.compatibility_level,d.is_read_committed_snapshot_on,d.snapshot_isolation_state_desc,
  d.is_recursive_triggers_on,d.is_ansi_nulls_on,d.is_ansi_padding_on,d.is_ansi_warnings_on,d.is_arithabort_on,
  d.is_concat_null_yields_null_on,d.is_numeric_roundabort_on,d.is_quoted_identifier_on,d.is_date_correlation_on,
  d.is_cursor_close_on_commit_on,d.is_local_cursor_default,d.is_ansi_null_default_on,d.is_temporal_history_retention_enabled
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.databases d
WHERE d.database_id=DB_ID();

INSERT @data
SELECT N'Schemas', QUOTENAME(s.name),
 (SELECT s.name,USER_NAME(s.principal_id) AS [owner]
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.schemas s
WHERE s.name=N'dbo' OR (s.name NOT IN (N'sys',N'INFORMATION_SCHEMA',N'guest') AND NOT EXISTS (
    SELECT 1 FROM sys.database_principals p WHERE p.name=s.name AND p.is_fixed_role=1));

INSERT @data
SELECT N'Tables', o.qn,
 (SELECT o.ownerName,t.temporal_type_desc,ho.qn AS historyTable,
  COL_NAME(t.object_id,per.start_column_id) AS periodStart,COL_NAME(t.object_id,per.end_column_id) AS periodEnd,
  t.history_retention_period,t.history_retention_period_unit_desc,t.is_memory_optimized,t.durability_desc,
  t.lock_escalation_desc,t.uses_ansi_nulls,t.is_filetable,t.is_external,t.is_node,t.is_edge
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.tables t JOIN @o o ON o.id=t.object_id LEFT JOIN @o ho ON ho.id=t.history_table_id
LEFT JOIN sys.periods per ON per.object_id=t.object_id;

INSERT @data
SELECT N'Columns', o.qn COLLATE DATABASE_DEFAULT+N'.'+QUOTENAME(c.name),
 (SELECT c.name,c.ordinal AS [ordinal],QUOTENAME(SCHEMA_NAME(ty.schema_id))+N'.'+QUOTENAME(ty.name) AS dataType,
  c.max_length,c.precision,c.scale,c.is_nullable,c.collation_name,c.is_identity,CONVERT(nvarchar(100),ic.seed_value) AS identitySeed,
  CONVERT(nvarchar(100),ic.increment_value) AS identityIncrement,ic.is_not_for_replication AS identityNotForReplication,
  c.is_computed,cc.definition AS computedDefinition,cc.is_persisted,cc.uses_database_collation,
  CASE WHEN df.is_system_named=0 THEN df.name END AS defaultName,df.is_system_named AS defaultAutoName,df.definition AS defaultDefinition,
  c.generated_always_type_desc,c.is_hidden,c.is_rowguidcol,c.is_ansi_padded,c.is_sparse,c.is_column_set,
  c.is_filestream,c.is_masked,mc.masking_function,c.encryption_type_desc,c.encryption_algorithm_name,
  c.is_xml_document,SCHEMA_NAME(x.schema_id) AS xmlSchema,x.name AS xmlCollection
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM (SELECT c0.*,ROW_NUMBER() OVER(PARTITION BY c0.object_id ORDER BY c0.column_id) AS ordinal FROM sys.columns AS c0) AS c
JOIN @o o ON o.id=c.object_id JOIN sys.types ty ON ty.user_type_id=c.user_type_id
LEFT JOIN sys.identity_columns ic ON ic.object_id=c.object_id AND ic.column_id=c.column_id
LEFT JOIN sys.computed_columns cc ON cc.object_id=c.object_id AND cc.column_id=c.column_id
LEFT JOIN sys.default_constraints df ON df.object_id=c.default_object_id
LEFT JOIN sys.masked_columns mc ON mc.object_id=c.object_id AND mc.column_id=c.column_id
LEFT JOIN sys.xml_schema_collections x ON x.xml_collection_id=c.xml_collection_id AND c.xml_collection_id<>0;

INSERT @data
SELECT N'Keys', o.qn COLLATE DATABASE_DEFAULT+N'.'+CASE WHEN k.is_system_named=0 THEN QUOTENAME(k.name) ELSE k.type+N':'+CONVERT(nvarchar(64),HASHBYTES('SHA2_256',keys1.cols),2) END,
 (SELECT k.type_desc,k.is_system_named,CASE WHEN k.is_system_named=0 THEN k.name END AS constraintName,
  i.type_desc AS indexType,JSON_QUERY(keys1.cols) AS [columns]
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.key_constraints k JOIN @o o ON o.id=k.parent_object_id
JOIN sys.indexes i ON i.object_id=k.parent_object_id AND i.index_id=k.unique_index_id
CROSS APPLY(SELECT (SELECT c.name,ic.key_ordinal,ic.is_descending_key FROM sys.index_columns ic
 JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id
 WHERE ic.object_id=i.object_id AND ic.index_id=i.index_id AND ic.key_ordinal>0 ORDER BY ic.key_ordinal
 FOR JSON PATH,INCLUDE_NULL_VALUES) AS cols) keys1;

INSERT @data
SELECT N'ForeignKeys', o.qn COLLATE DATABASE_DEFAULT+N'.'+COALESCE(QUOTENAME(IIF(f.is_system_named=0,f.name,NULL)),N'auto:'+CONVERT(nvarchar(64),HASHBYTES('SHA2_256',CONCAT(ro.qn,pairs.cols)),2)),
 (SELECT ro.qn AS target,f.is_system_named,f.update_referential_action_desc,f.delete_referential_action_desc,
  f.is_disabled,f.is_not_trusted,f.is_not_for_replication,JSON_QUERY(pairs.cols) AS [columns]
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.foreign_keys f JOIN @o o ON o.id=f.parent_object_id JOIN @o ro ON ro.id=f.referenced_object_id
CROSS APPLY (SELECT (SELECT fc.constraint_column_id AS ordinal,COL_NAME(fc.parent_object_id,fc.parent_column_id) AS sourceColumn,
 COL_NAME(fc.referenced_object_id,fc.referenced_column_id) AS targetColumn FROM sys.foreign_key_columns fc
 WHERE fc.constraint_object_id=f.object_id ORDER BY fc.constraint_column_id FOR JSON PATH,INCLUDE_NULL_VALUES) AS cols) pairs;

INSERT @data
SELECT N'Checks', o.qn COLLATE DATABASE_DEFAULT+N'.'+CASE WHEN ck.is_system_named=0 THEN QUOTENAME(ck.name) ELSE N'auto:'+CONVERT(nvarchar(64),HASHBYTES('SHA2_256',ck.definition),2) END,
 (SELECT COL_NAME(ck.parent_object_id,NULLIF(ck.parent_column_id,0)) AS boundColumn,ck.definition,ck.is_system_named,
  ck.is_not_trusted,ck.is_disabled,ck.is_not_for_replication,ck.uses_database_collation
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.check_constraints ck JOIN @o o ON o.id=ck.parent_object_id;

INSERT @data
SELECT N'Indexes', o.qn COLLATE DATABASE_DEFAULT+N'.'+CASE WHEN kc.is_system_named=1 THEN N'auto:'+CONVERT(nvarchar(64),HASHBYTES('SHA2_256',idx.cols),2) ELSE QUOTENAME(i.name) END,
 (SELECT i.type_desc,i.is_unique,i.is_primary_key,i.is_unique_constraint,i.is_disabled,i.has_filter,i.filter_definition,
  i.ignore_dup_key,i.fill_factor,i.is_padded,i.allow_row_locks,i.allow_page_locks,i.optimize_for_sequential_key,
  JSON_QUERY(idx.cols) AS [columns],sp.spatial_index_type_desc,st.tessellation_scheme,st.cells_per_object,
  st.level_1_grid_desc,st.level_2_grid_desc,st.level_3_grid_desc,st.level_4_grid_desc,
  CONVERT(varchar(50),st.bounding_box_xmin,3) AS xmin,CONVERT(varchar(50),st.bounding_box_ymin,3) AS ymin,
  CONVERT(varchar(50),st.bounding_box_xmax,3) AS xmax,CONVERT(varchar(50),st.bounding_box_ymax,3) AS ymax
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.indexes i JOIN @o o ON o.id=i.object_id
LEFT JOIN sys.key_constraints kc ON kc.parent_object_id=i.object_id AND kc.unique_index_id=i.index_id
LEFT JOIN sys.spatial_indexes sp ON sp.object_id=i.object_id AND sp.index_id=i.index_id
LEFT JOIN sys.spatial_index_tessellations st ON st.object_id=i.object_id AND st.index_id=i.index_id
CROSS APPLY (SELECT (SELECT c.name,ic.key_ordinal,ic.is_descending_key,ic.is_included_column,ic.partition_ordinal
 FROM sys.index_columns ic LEFT JOIN sys.columns c ON ic.object_id=c.object_id AND ic.column_id=c.column_id
 WHERE ic.object_id=i.object_id AND ic.index_id=i.index_id ORDER BY ic.index_column_id FOR JSON PATH,INCLUDE_NULL_VALUES) AS cols) idx
WHERE i.index_id>0 AND i.is_hypothetical=0;

INSERT @data
SELECT N'Types', QUOTENAME(SCHEMA_NAME(t.schema_id))+N'.'+QUOTENAME(t.name),
 (SELECT TYPE_NAME(t.system_type_id) AS baseType,t.max_length,t.precision,t.scale,t.is_nullable,t.collation_name,t.is_table_type,t.is_assembly_type
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.types t
WHERE t.is_user_defined=1;

INSERT @data
SELECT N'Synonyms', o.qn,
 (SELECT s.base_object_name
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.synonyms s JOIN @o o ON o.id=s.object_id;

INSERT @data
SELECT N'Sequences', o.qn,
 (SELECT TYPE_NAME(s.user_type_id) AS typeName,CONVERT(nvarchar(100),s.start_value) AS [start],
  CONVERT(nvarchar(100),s.increment) AS step,CONVERT(nvarchar(100),s.minimum_value) AS minimum,
  CONVERT(nvarchar(100),s.maximum_value) AS maximum,s.is_cycling,s.is_cached,s.cache_size,s.precision,s.scale
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.sequences s JOIN @o o ON o.id=s.object_id;


-- Визначення. Сканер міняє CRLF/CR лише поза рядками і цитованими іменами.
-- Зберігаються коментарі, літерали, регістр, роздільники та внутрішні пробіли.
DECLARE @mods TABLE(seq int IDENTITY PRIMARY KEY,id int,qn nvarchar(520),kind char(2),
                     rawText nvarchar(max),canonical nvarchar(max));
INSERT @mods(id,qn,kind,rawText)
SELECT o.id,o.qn,o.kind,sm.definition FROM @o o LEFT JOIN sys.sql_modules sm ON sm.object_id=o.id
WHERE o.kind IN ('V','P','TR','FN','IF','TF');
INSERT @mods(id,qn,kind,rawText)
SELECT t.object_id,N'DATABASE.'+QUOTENAME(t.name),'TR',sm.definition
FROM sys.triggers t LEFT JOIN sys.sql_modules sm ON sm.object_id=t.object_id
WHERE t.parent_class=0 AND t.is_ms_shipped=0;
IF EXISTS(SELECT 1 FROM @mods WHERE rawText IS NULL)
 THROW 57004,N'There is an encrypted or unavailable SQL definition.',1;

DECLARE @i int=1,@txt nvarchar(max),@norm nvarchar(max),@len int,@pos int,@mark int,
        @state int,@depth int,@ch nchar(1),@two nvarchar(2),@head int,@word nvarchar(16),@k int;
WHILE @i<=(SELECT COUNT(*) FROM @mods)
BEGIN
 SELECT @txt=rawText FROM @mods WHERE seq=@i;
 SELECT @len=LEN(@txt+N'#')-1,@pos=1,@mark=1,@norm=N'',@head=0,@depth=0,@state=0;
 WHILE @pos<=@len
 BEGIN
    SELECT @ch=SUBSTRING(@txt,@pos,1),@two=SUBSTRING(@txt,@pos,2);
    IF @state IN (1,2,3)
    BEGIN
      IF (@state=1 AND @ch=N'''') OR (@state=2 AND @ch=N'"') OR (@state=3 AND @ch=N']')
      BEGIN
        IF SUBSTRING(@txt,@pos+1,1)=@ch SET @pos+=1;
        ELSE SET @state=0;
      END;
      SET @pos+=1;
      CONTINUE;
    END;
    IF @ch IN (NCHAR(13),NCHAR(10))
    BEGIN
      IF @state=4 SET @state=0;
      IF @ch=NCHAR(13)
      BEGIN
        SET @norm+=SUBSTRING(@txt,@mark,@pos-@mark)+NCHAR(10);
        SET @pos+=IIF(SUBSTRING(@txt,@pos+1,1)=NCHAR(10),2,1);
        SET @mark=@pos;
      END
      ELSE SET @pos+=1;
      CONTINUE;
    END;
    IF @state=4 BEGIN SET @pos+=1; CONTINUE; END;
    IF @two=N'/*' BEGIN SET @state=5; SET @depth+=1; SET @pos+=2; CONTINUE; END;
    IF @state=5
    BEGIN
      IF @two=N'*/' BEGIN SET @depth-=1; IF @depth=0 SET @state=0; SET @pos+=2; END
      ELSE SET @pos+=1;
      CONTINUE;
    END;
    IF @two=N'--' BEGIN SET @state=4; SET @pos+=2; CONTINUE; END;
    IF @head=0 AND @ch NOT IN (NCHAR(9),N' ',NCHAR(65279))
    BEGIN
      -- Виключно оператор на початку DDL. Коментарі в середині заголовка не видаляємо.
      SET @head=1;
      SET @word=UPPER(SUBSTRING(@txt,@pos,6));
      SET @k=CASE WHEN @word=N'CREATE' THEN @pos+6 WHEN LEFT(@word,5)=N'ALTER' THEN @pos+5 ELSE 0 END;
      IF @k>0 AND SUBSTRING(@txt,@k,1) IN (N' ',NCHAR(9),NCHAR(13),NCHAR(10))
      BEGIN
        WHILE @k<=@len AND SUBSTRING(@txt,@k,1) IN (N' ',NCHAR(9),NCHAR(13),NCHAR(10)) SET @k+=1;
        IF @word=N'CREATE' AND UPPER(SUBSTRING(@txt,@k,2))=N'OR' AND SUBSTRING(@txt,@k+2,1) IN (N' ',NCHAR(9),NCHAR(13),NCHAR(10))
        BEGIN
          SET @k+=2;
          WHILE @k<=@len AND SUBSTRING(@txt,@k,1) IN (N' ',NCHAR(9),NCHAR(13),NCHAR(10)) SET @k+=1;
          IF UPPER(SUBSTRING(@txt,@k,5))=N'ALTER'
          BEGIN
            SET @k+=5;
            WHILE @k<=@len AND SUBSTRING(@txt,@k,1) IN (N' ',NCHAR(9),NCHAR(13),NCHAR(10)) SET @k+=1;
          END
          ELSE SET @k=0;
        END;
        IF @k>0
        BEGIN
          SET @norm+=SUBSTRING(@txt,@mark,@pos-@mark)+N'CREATE ';
          SELECT @pos=@k,@mark=@k;
          CONTINUE;
        END;
      END;
    END;
    IF @ch=N'''' SET @state=1;
    ELSE IF @ch=N'"' SET @state=2;
    ELSE IF @ch=N'[' SET @state=3;
    SET @pos+=1;
 END;
 UPDATE @mods SET canonical=@norm+SUBSTRING(@txt,@mark,@len-@mark+1) WHERE seq=@i;
 SET @i+=1;
END;

INSERT @data
SELECT CASE m.kind WHEN 'P' THEN N'Procedures' WHEN 'V' THEN N'Views' WHEN 'TR' THEN N'Triggers' ELSE N'Functions' END, m.qn,
 (SELECT RTRIM(m.kind) AS kind,o.ownerName,sm.uses_ansi_nulls,sm.uses_quoted_identifier,sm.is_schema_bound,
  sm.uses_database_collation,sm.is_recompiled,sm.null_on_null_input,sm.uses_native_compilation,
  CASE WHEN sm.execute_as_principal_id IS NULL THEN N'CALLER' WHEN sm.execute_as_principal_id=-2 THEN N'OWNER' ELSE USER_NAME(sm.execute_as_principal_id) END AS executeAsPrincipal,
  v.with_check_option,v.has_opaque_metadata,v.has_unchecked_assembly_data,
  tr.parent_class_desc,pr.qn AS parentObject,tr.is_disabled,tr.is_instead_of_trigger,tr.is_not_for_replication,
  JSON_QUERY((SELECT e.type_desc,e.is_first,e.is_last FROM sys.trigger_events e
    WHERE e.object_id=m.id ORDER BY e.type_desc COLLATE Latin1_General_100_BIN2 FOR JSON PATH,INCLUDE_NULL_VALUES)) AS [events],
  CONVERT(varchar(64),HASHBYTES('SHA2_256',m.canonical),2) AS definitionSHA256,m.canonical AS [definition]
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM @mods m JOIN sys.sql_modules sm ON sm.object_id=m.id LEFT JOIN @o o ON o.id=m.id
LEFT JOIN sys.views v ON v.object_id=m.id LEFT JOIN sys.triggers tr ON tr.object_id=m.id
LEFT JOIN @o pr ON pr.id=tr.parent_id;

INSERT @data
SELECT N'Parameters', CONCAT(m.qn COLLATE DATABASE_DEFAULT,N' / ',RIGHT(N'00000'+CONVERT(nvarchar(10),p.parameter_id),5),N' ',QUOTENAME(p.name)),
 (SELECT p.parameter_id AS ordinal,p.name,QUOTENAME(SCHEMA_NAME(ty.schema_id))+N'.'+QUOTENAME(ty.name) AS dataType,
  p.max_length,p.precision,p.scale,p.is_output,p.is_readonly,p.is_nullable,p.is_cursor_ref,p.is_xml_document,
  p.has_default_value,CONVERT(nvarchar(4000),p.default_value) AS catalogDefault,p.encryption_type_desc,
  SCHEMA_NAME(x.schema_id) AS xmlSchema,x.name AS xmlCollection
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.parameters p JOIN @mods m ON m.id=p.object_id JOIN sys.types ty ON ty.user_type_id=p.user_type_id
LEFT JOIN sys.xml_schema_collections x ON x.xml_collection_id=p.xml_collection_id AND p.xml_collection_id<>0;


-- 18 довідників. Бізнес-ключі провайдерів та політик не є ID каталогу SQL Server.
-- Створення провайдера не є параметром поведінки. Історичні межі двох політик порівнюються окремо.

-- Читаємо лише константні SELECT. Відсутня таблиця або колонка потрапить до ReadIssues.
DECLARE @lookups TABLE(n int IDENTITY PRIMARY KEY,src sysname,stmt nvarchar(max));
INSERT @lookups(src,stmt) VALUES
(N'OrderStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.OrderStatus / '',r.orderStatusCode),
 (SELECT r.orderStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.OrderStatus r;'),
(N'InteractionStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.InteractionStatus / '',r.interactionStatusCode),
 (SELECT r.interactionStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.InteractionStatus r;'),
(N'DealExecutionStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.DealExecutionStatus / '',r.dealExecutionStatusCode),
 (SELECT r.dealExecutionStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.DealExecutionStatus r;'),
(N'RequestInitiator',N'SELECT N''ReferenceData'', CONCAT(N''dbo.RequestInitiator / '',r.requestInitiatorCode),
 (SELECT r.requestInitiatorCode,r.initiatorDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.RequestInitiator r;'),
(N'AttemptStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.AttemptStatus / '',r.attemptStatusCode),
 (SELECT r.attemptStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.AttemptStatus r;'),
(N'ChatAccessPolicy',N'SELECT N''ReferenceData'', CONCAT(N''dbo.ChatAccessPolicy / '',r.interactionStatusCode),
 (SELECT r.interactionStatusCode,r.maxNumberMessages,r.policyStatusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.ChatAccessPolicy r;'),
(N'PricingPolicy',N'SELECT N''ReferenceData'', CONCAT(N''dbo.PricingPolicy / '',r.pricingPolicyId),
 (SELECT r.pricingPolicyId,r.commissionRate
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.PricingPolicy r;'),
(N'VerificationOutcome',N'SELECT N''ReferenceData'', CONCAT(N''dbo.VerificationOutcome / '',r.verificationCode),
 (SELECT r.verificationCode,r.outcomeDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.VerificationOutcome r;'),
(N'VerificationProvider',N'SELECT N''ReferenceData'', CONCAT(N''dbo.VerificationProvider / '',r.providerCode),
 (SELECT r.providerCode,r.providerId,r.providerName,r.isEnabled
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.VerificationProvider r;'),
(N'ConnectionStatusCode',N'SELECT N''ReferenceData'', CONCAT(N''dbo.ConnectionStatusCode / '',r.connectionCode),
 (SELECT r.connectionCode,r.connectionDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.ConnectionStatusCode r;'),
(N'DealParticipantSource',N'SELECT N''ReferenceData'', CONCAT(N''dbo.DealParticipantSource / '',r.participantSourceCode),
 (SELECT r.participantSourceCode,r.sourceDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.DealParticipantSource r;'),
(N'DealParticipantStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.DealParticipantStatus / '',r.participantStatusCode),
 (SELECT r.participantStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.DealParticipantStatus r;'),
(N'DealPhoneParticipantStatus',N'SELECT N''ReferenceData'', CONCAT(N''dbo.DealPhoneParticipantStatus / '',r.participantStatusCode),
 (SELECT r.participantStatusCode,r.statusDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.DealPhoneParticipantStatus r;'),
(N'InteractionParticipantRole',N'SELECT N''ReferenceData'', CONCAT(N''dbo.InteractionParticipantRole / '',r.interactionParticipantRoleCode),
 (SELECT r.interactionParticipantRoleCode,r.roleDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.InteractionParticipantRole r;'),
(N'ParticipantRole',N'SELECT N''ReferenceData'', CONCAT(N''dbo.ParticipantRole / '',r.participantRoleCode),
 (SELECT r.participantRoleCode,r.participantDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.ParticipantRole r;'),
(N'AllowedProposedRole',N'SELECT N''ReferenceData'', CONCAT(N''dbo.AllowedProposedRole / '',r.proposerCode),
 (SELECT r.proposerCode,r.proposerDescription
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.AllowedProposedRole r;'),
(N'PaymentOperationType',N'SELECT N''ReferenceData'', CONCAT(N''dbo.PaymentOperationType / '',r.operationCode),
 (SELECT r.operationCode,r.operationDescription,r.nextOperationCode
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.PaymentOperationType r;'),
(N'DealEditableFields',N'SELECT N''ReferenceData'', CONCAT(N''dbo.DealEditableFields / '',r.fieldCode),
 (SELECT r.fieldCode,r.proposerCode,r.deal_field_name,
   QUOTENAME(OBJECT_SCHEMA_NAME(r.deal_object_id))+N''.''+QUOTENAME(OBJECT_NAME(r.deal_object_id)) AS actualObject,c.name AS actualColumn,QUOTENAME(SCHEMA_NAME(t.schema_id))+N''.''+QUOTENAME(t.name) AS storedType,
   QUOTENAME(SCHEMA_NAME(ct.schema_id))+N''.''+QUOTENAME(ct.name) AS actualType,
   CONVERT(bit,CASE WHEN r.deal_object_id=OBJECT_ID(N''dbo.CollaborativeDeal'')
   AND c.name COLLATE Latin1_General_100_BIN2=r.deal_field_name COLLATE Latin1_General_100_BIN2
   AND r.deal_field_type_id=c.user_type_id THEN 1 ELSE 0 END) AS validBinding
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM dbo.DealEditableFields r
LEFT JOIN sys.columns c ON c.object_id=r.deal_object_id AND c.column_id=r.deal_column_id
LEFT JOIN sys.types t ON t.user_type_id=r.deal_field_type_id LEFT JOIN sys.types ct ON ct.user_type_id=c.user_type_id;'),
(N'ChatAccessPolicyHistory',N'SELECT N''PolicyTimeline'', CONCAT(N''dbo.ChatAccessPolicy / '',r.interactionStatusCode,N'' / '',r.rn),
 (SELECT r.interactionStatusCode,r.maxNumberMessages,r.policyStatusDescription,r.validFrom,r.validTo,r.isCurrent
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM (SELECT v.*,ROW_NUMBER() OVER (PARTITION BY v.interactionStatusCode ORDER BY v.validFrom,v.validTo,v.isCurrent,v.maxNumberMessages,v.policyStatusDescription COLLATE Latin1_General_100_BIN2) AS rn
 FROM (SELECT interactionStatusCode,maxNumberMessages,policyStatusDescription,validFrom,validTo,1 AS isCurrent FROM dbo.ChatAccessPolicy
       UNION ALL SELECT interactionStatusCode,maxNumberMessages,policyStatusDescription,validFrom,validTo,0 FROM dbo.ChatAccessPolicyHistory) AS v) r;'),
(N'PricingPolicyHistory',N'SELECT N''PolicyTimeline'', CONCAT(N''dbo.PricingPolicy / '',r.pricingPolicyId,N'' / '',r.rn),
 (SELECT r.pricingPolicyId,r.commissionRate,r.validFrom,r.validTo,r.isCurrent
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM (SELECT v.*,ROW_NUMBER() OVER (PARTITION BY v.pricingPolicyId ORDER BY v.validFrom,v.validTo,v.isCurrent,v.commissionRate) AS rn
 FROM (SELECT pricingPolicyId,commissionRate,validFrom,validTo,1 AS isCurrent FROM dbo.PricingPolicy
       UNION ALL SELECT pricingPolicyId,commissionRate,validFrom,validTo,0 FROM dbo.PricingPolicyHistory) AS v) r;');

DECLARE @lookup sysname,@read nvarchar(max);
SET @i=1;
WHILE @i<=(SELECT COUNT(*) FROM @lookups)
BEGIN
 SELECT @lookup=src,@read=stmt FROM @lookups WHERE n=@i;
 BEGIN TRY
   IF OBJECT_ID(N'dbo.'+QUOTENAME(@lookup),N'U') IS NULL THROW 57011,N'Expected a reference table.',1;
   INSERT @data(category,itemKey,payload) EXEC sys.sp_executesql @read;
 END TRY
 BEGIN CATCH
   IF ERROR_NUMBER() NOT IN (207,208,57011) THROW;
   INSERT @data VALUES(N'ReadIssues',N'dbo.'+@lookup,
     CONCAT(N'{"errorNumber":',ERROR_NUMBER(),N',"status":"missing or incompatible source"}'));
 END CATCH;
 SET @i+=1;
END;


-- Каталог зчитується до зміни контексту, включно з об’єктами, невидимими прикладному користувачу.
DECLARE @uid int=USER_ID(N'passby_backend');
DECLARE @schemas TABLE(qn nvarchar(260) COLLATE DATABASE_DEFAULT PRIMARY KEY);
INSERT @schemas SELECT itemKey FROM @data WHERE category=N'Schemas';
DECLARE @cols TABLE(qn nvarchar(520) COLLATE DATABASE_DEFAULT,cn sysname);
INSERT @cols SELECT o.qn,c.name FROM @o o JOIN sys.columns c ON c.object_id=o.id
WHERE o.kind IN ('U','V','IF','TF');

INSERT @data
SELECT N'BackendPrincipal',N'passby_backend',
 (SELECT p.default_schema_name,p.allow_encrypted_value_modifications,
    JSON_QUERY((SELECT r.name AS roleName FROM sys.database_role_members rm JOIN sys.database_principals r ON r.principal_id=rm.role_principal_id
      WHERE rm.member_principal_id=@uid ORDER BY r.name COLLATE Latin1_General_100_BIN2 FOR JSON PATH, INCLUDE_NULL_VALUES)) AS directRoles
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.database_principals p WHERE p.principal_id=@uid;

-- Невідома область явного дозволу має бути видимою помилкою, а не пропуском у звіті.
IF EXISTS(SELECT 1 FROM sys.database_permissions WHERE grantee_principal_id=@uid AND class NOT IN (0,1,3,4,6))
 THROW 57005,N'Backend has an additional permission class outside the supported scope. Inspect it before comparing.',1;
INSERT @data
SELECT N'ExplicitAccess',
 CONCAT(p.class_desc COLLATE DATABASE_DEFAULT,N' / ',x.n,N' / ',p.permission_name COLLATE DATABASE_DEFAULT,
        N' / ',COALESCE(QUOTENAME(COL_NAME(p.major_id,NULLIF(p.minor_id,0))) COLLATE DATABASE_DEFAULT,N'*'),
        N' / ',QUOTENAME(USER_NAME(p.grantor_principal_id)) COLLATE DATABASE_DEFAULT),
 (SELECT p.state_desc AS [state],p.permission_name AS permissionName,p.class_desc AS scopeType,
         x.n AS target,CASE WHEN p.class=1 AND p.minor_id>0 THEN COL_NAME(p.major_id,p.minor_id) END AS columnName,
         USER_NAME(p.grantor_principal_id) AS grantor
  FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
FROM sys.database_permissions p LEFT JOIN sys.types ut ON p.class=6 AND ut.user_type_id=p.major_id
CROSS APPLY(SELECT CASE p.class
   WHEN 0 THEN N'DATABASE'
   WHEN 1 THEN QUOTENAME(OBJECT_SCHEMA_NAME(p.major_id))+N'.'+QUOTENAME(OBJECT_NAME(p.major_id))
   WHEN 3 THEN QUOTENAME(SCHEMA_NAME(p.major_id))
   WHEN 4 THEN QUOTENAME(USER_NAME(p.major_id))
   WHEN 6 THEN QUOTENAME(SCHEMA_NAME(ut.schema_id))+N'.'+QUOTENAME(TYPE_NAME(p.major_id))
 END COLLATE DATABASE_DEFAULT AS n) x
WHERE p.grantee_principal_id=@uid;

DECLARE @asBackend bit=0;
BEGIN TRY
 EXECUTE AS USER=N'passby_backend';
 SET @asBackend=1;
 IF USER_NAME()<>N'passby_backend' THROW 57006,N'Incorrect audit context.',1;

 INSERT @data
 SELECT N'EffectiveDatabase',N'DATABASE',
  (SELECT JSON_QUERY((SELECT permission_name FROM sys.fn_my_permissions(NULL,'DATABASE')
   ORDER BY permission_name COLLATE Latin1_General_100_BIN2 FOR JSON PATH,INCLUDE_NULL_VALUES)) AS granted
   FOR JSON PATH,INCLUDE_NULL_VALUES,WITHOUT_ARRAY_WRAPPER);

 INSERT @data
 SELECT N'EffectiveSchemas',s.qn,
  (SELECT HAS_PERMS_BY_NAME(s.qn,'SCHEMA','SELECT') AS canSelect,HAS_PERMS_BY_NAME(s.qn,'SCHEMA','INSERT') AS canInsert,
    HAS_PERMS_BY_NAME(s.qn,'SCHEMA','UPDATE') AS canUpdate,HAS_PERMS_BY_NAME(s.qn,'SCHEMA','DELETE') AS canDelete,
    HAS_PERMS_BY_NAME(s.qn,'SCHEMA','EXECUTE') AS canExecute,HAS_PERMS_BY_NAME(s.qn,'SCHEMA','REFERENCES') AS canReference,
    HAS_PERMS_BY_NAME(s.qn,'SCHEMA','ALTER') AS canAlter,HAS_PERMS_BY_NAME(s.qn,'SCHEMA','CONTROL') AS canControl,
    HAS_PERMS_BY_NAME(s.qn,'SCHEMA','TAKE OWNERSHIP') AS canTakeOwnership,HAS_PERMS_BY_NAME(s.qn,'SCHEMA','VIEW DEFINITION') AS canViewDefinition
   FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
 FROM @schemas s;

 INSERT @data
 SELECT N'EffectiveObjects',o.qn,
  (SELECT RTRIM(o.kind) AS objectType,
    CASE WHEN o.kind IN ('U','V','IF','TF','FN') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','SELECT') END AS canSelect,
    CASE WHEN o.kind IN ('U','V') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','INSERT') END AS canInsert,
    CASE WHEN o.kind IN ('U','V','SO') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','UPDATE') END AS canUpdate,
    CASE WHEN o.kind IN ('U','V') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','DELETE') END AS canDelete,
    CASE WHEN o.kind IN ('P','FN') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','EXECUTE') END AS canExecute,
    CASE WHEN o.kind IN ('U','V','IF','TF','FN','SO') THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','REFERENCES') END AS canReference,
    CASE WHEN o.kind='U' THEN HAS_PERMS_BY_NAME(o.qn,'OBJECT','VIEW CHANGE TRACKING') END AS canViewChanges,
    HAS_PERMS_BY_NAME(o.qn,'OBJECT','ALTER') AS canAlter,HAS_PERMS_BY_NAME(o.qn,'OBJECT','CONTROL') AS canControl,
    HAS_PERMS_BY_NAME(o.qn,'OBJECT','TAKE OWNERSHIP') AS canTakeOwnership,
    HAS_PERMS_BY_NAME(o.qn,'OBJECT','VIEW DEFINITION') AS canViewDefinition
   FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
 FROM @o o WHERE o.kind NOT IN ('TR','SN');

 INSERT @data
 SELECT N'EffectiveColumns',c.qn+N'.'+QUOTENAME(c.cn),
   (SELECT HAS_PERMS_BY_NAME(c.qn,N'OBJECT',N'SELECT',c.cn,N'COLUMN') AS canSelect,
           HAS_PERMS_BY_NAME(c.qn,N'OBJECT',N'UPDATE',c.cn,N'COLUMN') AS canUpdate,
           HAS_PERMS_BY_NAME(c.qn,N'OBJECT',N'REFERENCES',c.cn,N'COLUMN') AS canReference,
           HAS_PERMS_BY_NAME(c.qn,N'OBJECT',N'UNMASK',c.cn,N'COLUMN') AS canUnmask
    FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER)
 FROM @cols c;
 REVERT;
 SET @asBackend=0;
END TRY
BEGIN CATCH
 IF @asBackend=1 REVERT;
 THROW;
END CATCH;


-- Унікальні ключі та байтово стабільний порядок, незалежний від default collation.
IF EXISTS(SELECT 1 FROM @data WHERE ISJSON(payload)<>1) THROW 57007,N'Invalid JSON payload.',1;
IF EXISTS(SELECT 1 FROM @data GROUP BY category,itemKey HAVING COUNT_BIG(*)>1)
 THROW 57008,N'Ambiguous item key. Inspect duplicate metadata before comparing.',1;

DECLARE @categories TABLE(category nvarchar(64) COLLATE Latin1_General_100_BIN2 PRIMARY KEY,
                           n int,items nvarchar(max),digest varchar(64));
DECLARE @names TABLE(category nvarchar(64) COLLATE Latin1_General_100_BIN2 PRIMARY KEY);
INSERT @names VALUES
 (N'ReadIssues'),(N'Database'),(N'Schemas'),(N'Tables'),(N'Columns'),(N'Keys'),(N'ForeignKeys'),(N'Checks'),(N'Indexes'),
 (N'Types'),(N'Synonyms'),(N'Sequences'),(N'Procedures'),(N'Views'),(N'Triggers'),(N'Functions'),(N'Parameters'),
 (N'ReferenceData'),(N'PolicyTimeline'),(N'BackendPrincipal'),(N'ExplicitAccess'),(N'EffectiveDatabase'),
 (N'EffectiveSchemas'),(N'EffectiveObjects'),(N'EffectiveColumns');
IF EXISTS (SELECT category FROM @data EXCEPT SELECT category FROM @names)
 THROW 57009,N'Unknown category. Comparison aborted.',1;
INSERT @categories(category,n,items,digest)
SELECT nm.category,(SELECT COUNT(*) FROM @data d WHERE d.category=nm.category),j.body,
 CONVERT(varchar(64),HASHBYTES('SHA2_256',j.body),2)
FROM @names nm CROSS APPLY (
 SELECT (SELECT d.itemKey AS [key],CONVERT(varchar(64),HASHBYTES('SHA2_256',d.payload),2) AS sha256,
           JSON_QUERY(d.payload) AS [value] FROM @data d WHERE d.category=nm.category
         ORDER BY d.itemKey FOR JSON PATH, INCLUDE_NULL_VALUES) AS body
) j;

DECLARE @core varchar(64),@full varchar(64),@doc nvarchar(max);
SELECT @core=CONVERT(varchar(64),HASHBYTES('SHA2_256',
 (SELECT category,digest AS sha256 FROM @categories WHERE category<>N'PolicyTimeline' ORDER BY category FOR JSON PATH)),2);
SELECT @full=CONVERT(varchar(64),HASHBYTES('SHA2_256',
 (SELECT category,digest AS sha256 FROM @categories ORDER BY category FOR JSON PATH)),2);
DECLARE @complete bit=IIF(EXISTS(SELECT 1 FROM @data WHERE category=N'ReadIssues'),0,1);
SELECT @doc=(SELECT N'PassBy.S34.1' AS formatVersion,@complete AS complete,@core AS implementationSHA256,@full AS withTimelineSHA256,
 JSON_QUERY((SELECT category,n AS itemCount,digest AS sha256,JSON_QUERY(items) AS items FROM @categories
    ORDER BY category FOR JSON PATH,INCLUDE_NULL_VALUES)) AS categories
 FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER);
IF ISNULL(ISJSON(@doc),0)<>1 THROW 57010,N'Incomplete canonical document.',1;

DECLARE @pieces TABLE(part int PRIMARY KEY);
DECLARE @step int=1950,@part int=1,@longest bigint;
SELECT @longest=MAX(bytes) FROM (
 SELECT DATALENGTH(@doc) AS bytes UNION ALL SELECT MAX(DATALENGTH(rawText)) FROM @mods
 UNION ALL SELECT MAX(DATALENGTH(payload)) FROM @data) x;
WHILE (@part-1)*@step<@longest/2
BEGIN
 INSERT @pieces VALUES(@part);
 SET @part+=1;
END;

SELECT N'PassBy.S34.1' AS formatVersion,@complete AS complete,@core AS implementationSHA256,@full AS withTimelineSHA256,
       (SELECT COUNT(*) FROM @categories) AS categoryCount,(SELECT COUNT(*) FROM @data) AS itemCount,
       DATALENGTH(@doc) AS jsonBytesUTF16LE,CONVERT(varchar(64),HASHBYTES('SHA2_256',@doc),2) AS jsonSHA256;

SELECT category,n AS itemCount,digest AS categorySHA256,
 CAST(IIF(category=N'PolicyTimeline',0,1) AS bit) AS inImplementationHash FROM @categories ORDER BY category;

SELECT d.category,d.itemKey,CONVERT(varchar(64),HASHBYTES('SHA2_256',d.payload),2) AS itemSHA256,p.part,
       SUBSTRING(d.payload,1+(p.part-1)*@step,@step) AS valueChunk
FROM @data d JOIN @pieces p ON (p.part-1)*@step<LEN(d.payload+N'#')-1
ORDER BY d.category,d.itemKey,p.part;

SELECT p.part,SUBSTRING(@doc,1+(p.part-1)*@step,@step) AS jsonChunk
FROM @pieces p WHERE (p.part-1)*@step<LEN(@doc+N'#')-1 ORDER BY p.part;

SELECT m.qn AS moduleName,CONVERT(varchar(64),HASHBYTES('SHA2_256',m.rawText),2) AS rawSHA256,
       CONVERT(varchar(64),HASHBYTES('SHA2_256',m.canonical),2) AS normalizedSHA256,
       p.part,SUBSTRING(m.rawText,1+(p.part-1)*@step,@step) AS originalTextChunk
FROM @mods m JOIN @pieces p ON (p.part-1)*@step<LEN(m.rawText+N'#')-1
ORDER BY m.qn COLLATE Latin1_General_100_BIN2,p.part;
