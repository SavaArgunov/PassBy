/*
    ВАЖЛИВО: ЖИТТЄВИЙ ЦИКЛ ТЕСТОВОГО МЕРЧАНТА

    Цей скрипт створює синтетичний MerchantAccount (SIM)
    виключно для генерації тестових платіжних операцій.

    Особливості архітектури БД:

    1. MerchantAccount є адміністративною конфігурацією.
       Backend не має права самостійно створювати мерчантів.

    2. Платіжні операції зберігають посилання на мерчанта,
       через якого вони були здійснені.

    3. Видалення мерчанта за наявності пов'язаних платіжних
       операцій заборонене обмеженням зовнішнього ключа.

    ПРИ ІНТЕГРАЦІЇ WAYFORPAY:

    - Створити окремий MerchantAccount для реального WFP.
    - Не замінювати реквізити SIM-мерчанта реальними.
    - Не надсилати синтетичні платіжні операції до WFP.
    - Зберігати SIM-мерчанта як частину тестової історії.

    Повне видалення тестового мерчанта потребує окремої
    узгодженої процедури очищення залежних тестових даних.
*/

/*
PassBy_PrepareSimMerchant.sql    |    PassBy — підготовка конфігурації SIM
Контракт a00b34f25b9e7bb6815f99315a803b86811bdf6f, dbo.MerchantAccount.
Запусти ПЕРШИМ в ізольованій тестовій БД від dbo або адміністратора db_owner.
Вимкни обробники реальних платежів і сповіщень. Реальних ключів чи реквізитів немає.
У новому вікні SSMS окремо можна дізнатися назви запитом
SELECT CONVERT(nvarchar(256),SERVERPROPERTY('ServerName')), DB_NAME();
Впиши їх нижче, вкажи @Confirm = N'PREPARE SIM ONLY' та виконай весь файл.
Єдиний дозволений запис має providerCode = SIM, externalAccountReference = passby-seed-sim-v1.
Повторне виконання поверне той самий ID. Відмінність регістру або пробіли спричинять зупинку.
Далі виконай PassBy_SeedTestData.sql в цій самій БД. Не видавай Backend додаткових прав.
*/
DECLARE @ExpectedServer nvarchar(256) = N'passby-sql',
        @ExpectedDatabase nvarchar(256) = N'PassBy',
        @Confirm nvarchar(128) = N'PREPARE SIM ONLY';

IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) <> 0
BEGIN
    RAISERROR(N'Відкрий окреме вікно SSMS без відкритих або неявних транзакцій.',16,1);
    RETURN;
END;
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET ARITHABORT ON;
SET QUOTED_IDENTIFIER ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

DECLARE @Server nvarchar(256) = CONVERT(nvarchar(256),SERVERPROPERTY('ServerName'));
IF @Server IS NULL OR NULLIF(TRIM(@ExpectedServer),N'') IS NULL
   OR @Server COLLATE Latin1_General_100_BIN2 <> @ExpectedServer OR DATALENGTH(@Server) <> DATALENGTH(@ExpectedServer)
   OR NULLIF(TRIM(@ExpectedDatabase),N'') IS NULL OR DB_ID() <= 4
   OR DB_NAME() COLLATE Latin1_General_100_BIN2 <> @ExpectedDatabase OR DATALENGTH(DB_NAME()) <> DATALENGTH(@ExpectedDatabase)
   OR ISNULL(@Confirm,N'') COLLATE Latin1_General_100_BIN2 <> N'PREPARE SIM ONLY'
   OR DATALENGTH(@Confirm) <> DATALENGTH(N'PREPARE SIM ONLY')
    THROW 59001, N'Зупинено. Перевір сервер, тестову БД та фразу підтвердження в заголовку.', 1;

IF USER_NAME() <> N'dbo' AND ISNULL(IS_ROLEMEMBER(N'db_owner'),0) <> 1
    THROW 59002, N'Потрібен адміністративний контекст БД.', 1;
IF OBJECT_ID(N'dbo.MerchantAccount',N'U') IS NULL
   OR ISNULL(HAS_PERMS_BY_NAME(N'dbo.MerchantAccount',N'OBJECT',N'INSERT'),0) <> 1
    THROW 59003, N'Недоступна таблиця MerchantAccount або право додавання.', 1;

DECLARE @MerchantId bigint, @Added bit = 0;
BEGIN TRY
    BEGIN TRANSACTION;
    SELECT @MerchantId = merchantAccountId
    FROM dbo.MerchantAccount WITH (UPDLOCK,HOLDLOCK)
    WHERE providerCode = 'SIM' AND externalAccountReference = N'passby-seed-sim-v1';
    IF @MerchantId IS NULL
    BEGIN
        INSERT dbo.MerchantAccount(providerCode,externalAccountReference)
        VALUES ('SIM',N'passby-seed-sim-v1');
        SET @MerchantId = CONVERT(bigint,SCOPE_IDENTITY());
        SET @Added = 1;
    END;
    IF NOT EXISTS
       (SELECT 1 FROM dbo.MerchantAccount WHERE merchantAccountId = @MerchantId
        AND providerCode COLLATE Latin1_General_100_BIN2 = 'SIM' AND DATALENGTH(providerCode) = 3
        AND externalAccountReference COLLATE Latin1_General_100_BIN2 = N'passby-seed-sim-v1'
        AND DATALENGTH(externalAccountReference) = DATALENGTH(N'passby-seed-sim-v1'))
        THROW 59004, N'Конфлікт ідентифікатора тестового мерчанта. Дані залишено без змін.', 1;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
SELECT @MerchantId AS merchantAccountId, 'SIM' AS providerCode,
       N'passby-seed-sim-v1' AS externalAccountReference, @Added AS insertedThisRun;
