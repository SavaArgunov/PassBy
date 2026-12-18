SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'PassBy'
   OR CONVERT(int, SERVERPROPERTY('EngineEdition')) <> 5
   OR @@TRANCOUNT <> 0
   OR (@@OPTIONS & 2) <> 0
    THROW 56120, N'Invalid migration environment.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @ObjectId int =
        OBJECT_ID(N'dbo.DeliveryStage', N'U');

    IF @ObjectId IS NULL
        THROW 56121, N'DeliveryStage not found.', 1;

    IF EXISTS (
        SELECT 1
        FROM sys.foreign_keys
        WHERE referenced_object_id = @ObjectId
           OR parent_object_id = @ObjectId
    )
    OR EXISTS (
        SELECT 1
        FROM sys.sql_expression_dependencies
        WHERE referenced_id = @ObjectId
           OR (
               referenced_schema_name = N'dbo'
               AND referenced_entity_name = N'DeliveryStage'
           )
    )
    OR EXISTS (
        SELECT 1
        FROM sys.triggers
        WHERE parent_id = @ObjectId
    )
    OR EXISTS (
        SELECT 1
        FROM sys.security_predicates
        WHERE target_object_id = @ObjectId
    )
        THROW 56122, N'DeliveryStage has dependencies.', 1;

    IF (
        SELECT COUNT_BIG(*)
        FROM dbo.DeliveryStage WITH (TABLOCKX, HOLDLOCK)
    ) <> 4
        THROW 56123, N'Unexpected DeliveryStage data.', 1;

    DROP TABLE dbo.DeliveryStage;

    COMMIT TRANSACTION;

    SELECT N'PASS' AS result,
           N'Legacy DeliveryStage removed.' AS description;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;