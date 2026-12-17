SET NOCOUNT ON;
SET XACT_ABORT ON;

IF DB_NAME() <> N'PassBy' OR CONVERT(int, SERVERPROPERTY('EngineEdition')) <> 5
    THROW 56100, N'Виконуй лише в Azure SQL Database PassBy.', 1;
IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) <> 0
    THROW 56101, N'Потрібна окрема сесія без відкритої транзакції.', 1;

IF COL_LENGTH(N'dbo.UserAccount', N'phoneConfirmedAtUtc') IS NULL
   OR OBJECT_ID(N'dbo.ConfirmUserPhoneNumber', N'P') IS NULL
   OR COL_LENGTH(N'dbo.CollaborativeDeal', N'negotiationId') IS NULL
    THROW 56109, N'Спочатку заверши основну міграцію.', 1;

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
    IF EXISTS (SELECT 1 FROM @Phones AS p
               LEFT JOIN dbo.UserAccount AS u WITH (UPDLOCK, HOLDLOCK) ON u.userId = p.userId
               WHERE u.userId IS NULL OR u.phoneNumber IS NULL
                  OR u.phoneNumber <> p.phoneNumber OR u.isBlocked <> 0)
        THROW 56110, N'Акаунти або тестові телефони не відповідають підготовленим даним.', 1;

    DECLARE @UserId bigint, @PhoneNumber nvarchar(32);
    DECLARE phone_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT userId, phoneNumber FROM @Phones ORDER BY userId;
    OPEN phone_cursor;
    FETCH NEXT FROM phone_cursor INTO @UserId, @PhoneNumber;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.ConfirmUserPhoneNumber @UserId = @UserId, @PhoneNumber = @PhoneNumber;
        FETCH NEXT FROM phone_cursor INTO @UserId, @PhoneNumber;
    END;
    CLOSE phone_cursor;
    DEALLOCATE phone_cursor;

    IF (SELECT COUNT_BIG(*) FROM dbo.UserAccount AS u
        JOIN @Phones AS p ON p.userId = u.userId AND p.phoneNumber = u.phoneNumber
        WHERE u.phoneConfirmedAtUtc IS NOT NULL) <> 11
        THROW 56111, N'Не всі тестові телефони підтверджені.', 1;

    COMMIT TRANSACTION;
    SELECT N'PASS' AS testPhoneConfirmation, 11 AS confirmedPhones;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
