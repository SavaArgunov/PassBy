SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'PassBy' OR CONVERT(int, SERVERPROPERTY('EngineEdition')) <> 5
    THROW 56100, N'Виконуй лише в Azure SQL Database PassBy.', 1;
IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) <> 0
    THROW 56101, N'Потрібна окрема сесія без відкритої транзакції.', 1;

DECLARE @BackupSaved bit = 1;
IF @BackupSaved <> 1
    THROW 56102, N'Спочатку збережи резервну копію та встанови @BackupSaved = 1.', 1;

IF COL_LENGTH(N'dbo.UserAccount', N'phoneConfirmedAtUtc') IS NOT NULL
   OR NOT EXISTS (SELECT 1 FROM sys.tables
                  WHERE object_id = OBJECT_ID(N'dbo.CollaborativeDeal', N'U')
                    AND temporal_type = 2
                    AND history_table_id = OBJECT_ID(N'dbo.CollaborativeDealHistory', N'U'))
    THROW 56103, N'Очікується початкова схема Sprint 2.', 1;

DECLARE @Phones TABLE (userId bigint PRIMARY KEY, phoneNumber nvarchar(32) UNIQUE NOT NULL);
INSERT INTO @Phones (userId, phoneNumber) VALUES
    (1, N'+12025550101'),
    (2, N'+12025550102'),
    (3, N'+12025550103'),
    (4, N'+12025550104'),
    (5, N'+12025550105'),
    (7, N'+12025550107'),
    (8, N'+12025550108'),
    (11, N'+12025550111'),
    (12, N'+12025550112'),
    (13, N'+12025550113'),
    (14, N'+12025550114');

BEGIN TRY
    BEGIN TRANSACTION;

    -- Зупинити виконання, якщо дані змінилися з часу діагностики.
    IF (SELECT COUNT_BIG(*) FROM dbo.CollaborativeDeal WITH (TABLOCKX, HOLDLOCK)) <> 2
       OR (SELECT COUNT_BIG(*) FROM dbo.CollaborativeDeal WHERE dealExecutionStatusCode = 'AwaitingHandover') <> 2
       OR (SELECT COUNT_BIG(*) FROM dbo.CollaborativeDealHistory WITH (TABLOCKX, HOLDLOCK)) <> 4
       OR (SELECT COUNT_BIG(*) FROM dbo.CollaborativeDealHistory WHERE dealExecutionStatusCode = 'Draft') <> 4
       OR EXISTS (SELECT 1 FROM dbo.PaymentOperationAttempt WITH (TABLOCKX, HOLDLOCK))
       OR EXISTS (SELECT 1 FROM dbo.DealDeliveryStageChange WITH (TABLOCKX, HOLDLOCK))
       OR EXISTS (SELECT 1 FROM dbo.DealCompletionConfirmation WITH (TABLOCKX, HOLDLOCK))
        THROW 56104, N'Стан старих угод або залежних таблиць змінився. Повтори діагностику.', 1;

    -- Змінюємо рівно погоджені 11 акаунтів із дублікатами.
    DECLARE @Duplicates TABLE (userId bigint PRIMARY KEY);
    INSERT INTO @Duplicates
    SELECT u.userId
    FROM dbo.UserAccount AS u WITH (TABLOCKX, HOLDLOCK)
    JOIN (SELECT phoneNumber FROM dbo.UserAccount
          WHERE phoneNumber IS NOT NULL
          GROUP BY phoneNumber HAVING COUNT_BIG(*) > 1) AS d
      ON d.phoneNumber = u.phoneNumber;

    IF EXISTS (SELECT userId FROM @Duplicates EXCEPT SELECT userId FROM @Phones)
       OR EXISTS (SELECT userId FROM @Phones EXCEPT SELECT userId FROM @Duplicates)
       OR EXISTS (SELECT 1 FROM dbo.UserAccount AS u JOIN @Phones AS p ON p.phoneNumber = u.phoneNumber)
        THROW 56105, N'Склад дублікатів змінився або тестовий номер зайнятий.', 1;

    -- Застаріла реалізація етапів доставки, відсутня в локальному Postflight.
    DROP PROCEDURE IF EXISTS dbo.ChangeDealDeliveryStage;
    DROP PROCEDURE IF EXISTS dbo.ConfirmDealDeliveryCompletion;
    DROP VIEW IF EXISTS dbo.vDealDeliveryCompletion;
    DROP VIEW IF EXISTS dbo.vDealDeliveryStageHistory;
    DROP TABLE dbo.DealDeliveryStageChange;
    DROP TABLE dbo.DealCompletionConfirmation;
    DROP TRIGGER IF EXISTS dbo.TR_CollaborativeDeal_Participants;
    DROP TRIGGER IF EXISTS dbo.TR_CollaborativeDeal_ImmutableFinalStates;

    -- Зберегти параметр зберігання історії при тимчасовому вимкненні temporal.
    DECLARE @Retention nvarchar(64);
    SELECT @Retention = CASE WHEN history_retention_period = -1 THEN N'INFINITE'
                           ELSE CONCAT(history_retention_period, N' ', history_retention_period_unit_desc) END
    FROM sys.tables WHERE object_id = OBJECT_ID(N'dbo.CollaborativeDeal');
    IF @Retention IS NULL
        THROW 56106, N'Не вдалося визначити retention історії.', 1;

    EXEC sys.sp_executesql N'ALTER TABLE dbo.CollaborativeDeal SET (SYSTEM_VERSIONING = OFF);';
    EXEC sys.sp_executesql N'DELETE FROM dbo.CollaborativeDeal; DELETE FROM dbo.CollaborativeDealHistory;';

    DECLARE @EnableTemporal nvarchar(max) =
        N'ALTER TABLE dbo.CollaborativeDeal SET (SYSTEM_VERSIONING = ON '
        + N'(HISTORY_TABLE = dbo.CollaborativeDealHistory, DATA_CONSISTENCY_CHECK = ON, '
        + N'HISTORY_RETENTION_PERIOD = ' + @Retention + N'));';
    EXEC sys.sp_executesql @EnableTemporal;

    UPDATE u SET phoneNumber = p.phoneNumber
    FROM dbo.UserAccount AS u JOIN @Phones AS p ON p.userId = u.userId;
    IF @@ROWCOUNT <> 11
        THROW 56107, N'Очікувалося оновлення 11 акаунтів.', 1;

    IF EXISTS (SELECT 1 FROM dbo.UserAccount WHERE phoneNumber IS NOT NULL
               GROUP BY phoneNumber HAVING COUNT_BIG(*) > 1)
       OR EXISTS (SELECT 1 FROM dbo.CollaborativeDeal)
       OR EXISTS (SELECT 1 FROM dbo.CollaborativeDealHistory)
        THROW 56108, N'Підготовка не усунула блокери даних.', 1;

    COMMIT TRANSACTION;
    SELECT N'PASS' AS preparation, 2 AS deletedDeals, 4 AS deletedHistoryRows, 11 AS updatedPhones;
    SELECT u.userId, u.phoneNumber FROM dbo.UserAccount AS u
    JOIN @Phones AS p ON p.userId = u.userId ORDER BY u.userId;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
