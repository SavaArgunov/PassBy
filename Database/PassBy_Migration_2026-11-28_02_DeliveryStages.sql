/*
PassBy | Migration 2026-11-28 (02) | Етапи доставки та історія їх змін

Потребує PassBy_Migration_2026-11-28_01_DealParticipants.sql.
Запускати від імені dbo у базі PassBy (sqlcmd: -I -b, або SSMS).
Скрипт ідемпотентний: повторний запуск не змінює результат.

Що додає:
    DeliveryStage                — довідник етапів посилки:
                                   PickedUp (Забрана), InProgress (У процесі),
                                   Delivered (Доставлена), Problem (Проблема).
    DealDeliveryStageChange      — append-only журнал переходів між етапами
                                   погодженої угоди: етап, час, виконавець,
                                   причина проблеми. Поточний етап — останній
                                   запис журналу, окремо не зберігається.
    vDealDeliveryStageHistory    — журнал з попереднім етапом та ознакою
                                   поточного запису.
    ChangeDealDeliveryStage      — єдиний спосіб змінити етап.

Зв'язок зі станом угоди (DealExecutionStatus):
    PickedUp можна встановити лише з AwaitingHandover; разом з ним угода
    атомарно переходить у InTransit. Решта етапів (InProgress, Problem)
    змінюються, поки угода InTransit. Delivered встановлює лише процедура
    взаємного підтвердження завершення (міграція 03).

Правила переходів:
    (немає)           -> PickedUp     кур'єр
    PickedUp          -> InProgress   кур'єр
    PickedUp          -> Problem      будь-який учасник угоди, з причиною
    InProgress        -> Problem      будь-який учасник угоди, з причиною
    Problem           -> InProgress   кур'єр (проблему вирішено)
    Delivered                         фінальний етап

Геолокація кур'єра не зберігається.

Права backend:
    журнал змінюється лише через процедури (прямий INSERT/UPDATE/DELETE
    заборонено); ConfirmDealHandover більше не виконується backend напряму,
    щоб передача посилки завжди мала запис PickedUp у журналі.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF DB_NAME() <> N'PassBy'
    THROW 51820, N'Invalid target database.', 1;

IF OBJECT_ID(N'dbo.TR_CollaborativeDeal_Participants', N'TR') IS NULL
    THROW 51820, N'Expected migration 2026-11-28 (01) is missing.', 1;

IF DATABASE_PRINCIPAL_ID(N'passby_backend') IS NULL
    THROW 51820, N'Expected backend principal missing.', 1;
GO

--------------------------------------------------
-- 1. Довідник етапів
--------------------------------------------------

IF OBJECT_ID(N'dbo.DeliveryStage', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DeliveryStage
    (
        deliveryStageCode VARCHAR(64) NOT NULL,
        stageDescription NVARCHAR(500) NOT NULL,

        CONSTRAINT PK_DeliveryStage
            PRIMARY KEY (deliveryStageCode)
    );
END;
GO

MERGE dbo.DeliveryStage AS target
USING
(
    VALUES
        ('PickedUp',   N'Забрана: кур''єр отримав посилку від відправника, передачу підтверджено кодом.'),
        ('InProgress', N'У процесі: посилка в дорозі до отримувача.'),
        ('Delivered',  N'Доставлена: вручення посилки підтвердили обидві сторони угоди. Фінальний етап.'),
        ('Problem',    N'Проблема: учасник угоди повідомив про проблему з доставкою, причина обов''язкова.')
) AS source (deliveryStageCode, stageDescription)
    ON target.deliveryStageCode = source.deliveryStageCode
WHEN MATCHED AND target.stageDescription <> source.stageDescription THEN
    UPDATE SET stageDescription = source.stageDescription
WHEN NOT MATCHED THEN
    INSERT (deliveryStageCode, stageDescription)
    VALUES (source.deliveryStageCode, source.stageDescription);
GO

--------------------------------------------------
-- 2. Журнал переходів
--------------------------------------------------

IF OBJECT_ID(N'dbo.DealDeliveryStageChange', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DealDeliveryStageChange
    (
        dealDeliveryStageChangeId BIGINT IDENTITY(1,1) NOT NULL,

        collaborativeDealId BIGINT NOT NULL,

        -- Порядковий номер переходу в межах угоди.
        -- Унікальність серіалізує паралельні зміни етапу.
        stageSequence INT NOT NULL,

        deliveryStageCode VARCHAR(64) NOT NULL,

        changedAtUtc DATETIME2(7) NOT NULL
            CONSTRAINT DF_DealDeliveryStageChange_ChangedAtUtc
            DEFAULT (SYSUTCDATETIME()),

        changedByUserId BIGINT NOT NULL,

        problemReason NVARCHAR(1000) NULL,

        CONSTRAINT PK_DealDeliveryStageChange
            PRIMARY KEY (dealDeliveryStageChangeId),

        CONSTRAINT UQ_DealDeliveryStageChange_Sequence
            UNIQUE (collaborativeDealId, stageSequence),

        CONSTRAINT FK_DealDeliveryStageChange_Deal
            FOREIGN KEY (collaborativeDealId)
            REFERENCES dbo.CollaborativeDeal (collaborativeDealId),

        CONSTRAINT FK_DealDeliveryStageChange_Stage
            FOREIGN KEY (deliveryStageCode)
            REFERENCES dbo.DeliveryStage (deliveryStageCode),

        CONSTRAINT FK_DealDeliveryStageChange_ChangedBy
            FOREIGN KEY (changedByUserId)
            REFERENCES dbo.UserAccount (userId),

        CONSTRAINT CK_DealDeliveryStageChange_Sequence
            CHECK (stageSequence >= 1),

        CONSTRAINT CK_DealDeliveryStageChange_ProblemReason
            CHECK
            (
                (
                    deliveryStageCode = 'Problem'
                    AND problemReason IS NOT NULL
                    AND LEN(TRIM(problemReason)) > 0
                )
                OR
                (
                    deliveryStageCode <> 'Problem'
                    AND problemReason IS NULL
                )
            )
    );
END;
GO

CREATE OR ALTER TRIGGER dbo.TR_DealDeliveryStageChange_AppendOnly
ON dbo.DealDeliveryStageChange
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM deleted)
        THROW 51830,
            N'Delivery stage history is append-only.',
            1;
END;
GO

--------------------------------------------------
-- 3. Відновлення журналу для вже переданих посилок
--
-- Угоди, які пройшли ConfirmDealHandover до цієї міграції,
-- отримують запис PickedUp від імені кур'єра з часом переходу
-- угоди в InTransit (за temporal-історією).
--------------------------------------------------

INSERT INTO dbo.DealDeliveryStageChange
(
    collaborativeDealId,
    stageSequence,
    deliveryStageCode,
    changedAtUtc,
    changedByUserId,
    problemReason
)
SELECT
    cd.collaborativeDealId,
    1,
    'PickedUp',
    COALESCE(
        (
            SELECT MIN(v.validFrom)
            FROM dbo.CollaborativeDeal
                FOR SYSTEM_TIME ALL AS v
            WHERE v.collaborativeDealId = cd.collaborativeDealId
              AND v.dealExecutionStatusCode = 'InTransit'
        ),
        cd.agreedAtUtc
    ),
    d.authorDelivererUserId,
    NULL
FROM dbo.CollaborativeDeal AS cd
INNER JOIN dbo.InteractionContext AS ic
    ON ic.interactionContextId = cd.interactionContextId
INNER JOIN dbo.DelivererIntent AS d
    ON d.delivererIntentId = ic.delivererIntentId
WHERE cd.dealExecutionStatusCode IN ('InTransit', 'AwaitingPayout', 'Fulfilled')
  AND NOT EXISTS
  (
      SELECT 1
      FROM dbo.DealDeliveryStageChange AS s
      WHERE s.collaborativeDealId = cd.collaborativeDealId
  );
GO

--------------------------------------------------
-- 4. Представлення журналу
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vDealDeliveryStageHistory
AS
SELECT
    s.dealDeliveryStageChangeId,
    s.collaborativeDealId,
    s.stageSequence,

    LAG(s.deliveryStageCode) OVER
    (
        PARTITION BY s.collaborativeDealId
        ORDER BY s.stageSequence
    ) AS previousDeliveryStageCode,

    s.deliveryStageCode,
    s.changedAtUtc,
    s.changedByUserId,
    s.problemReason,

    CAST(
        CASE
            WHEN s.stageSequence = MAX(s.stageSequence) OVER
                (PARTITION BY s.collaborativeDealId)
                THEN 1
            ELSE 0
        END
        AS BIT
    ) AS isCurrent
FROM dbo.DealDeliveryStageChange AS s;
GO

--------------------------------------------------
-- 5. Зміна етапу
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.ChangeDealDeliveryStage
    @CollaborativeDealId BIGINT,
    @ActorUserId BIGINT,
    @NewStageCode VARCHAR(64),
    @ProblemReason NVARCHAR(1000) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    /*
        Перехід посилки на новий етап доставки.

        Правила:
        1. Виконавець бере участь в угоді.
        2. PickedUp, InProgress встановлює лише кур'єр.
        3. Problem може повідомити будь-який учасник,
           причина обов'язкова.
        4. Delivered встановлюється лише взаємним
           підтвердженням завершення.
        5. PickedUp потребує AwaitingHandover і переводить
           угоду в InTransit; інші етапи потребують InTransit.
        6. Перевірку коду передачі виконує backend
           перед викликом процедури.
    */

    SET @ProblemReason = NULLIF(TRIM(@ProblemReason), N'');

    --------------------------------------------------
    -- 1. Валідація параметрів
    --------------------------------------------------

    IF @CollaborativeDealId IS NULL
       OR @ActorUserId IS NULL
       OR @NewStageCode IS NULL
       OR NOT EXISTS
          (
              SELECT 1 FROM dbo.DeliveryStage
              WHERE deliveryStageCode = @NewStageCode
          )
        THROW 51821, N'Invalid delivery stage parameters.', 1;

    IF @NewStageCode = 'Delivered'
        THROW 51822, N'Delivered is set by mutual completion confirmation only.', 1;

    IF (@NewStageCode = 'Problem' AND @ProblemReason IS NULL)
       OR (@NewStageCode <> 'Problem' AND @ProblemReason IS NOT NULL)
        THROW 51823, N'Problem reason is required for Problem stage only.', 1;

    --------------------------------------------------
    -- 2. Локальні змінні
    --------------------------------------------------

    DECLARE @InteractionContextId BIGINT;
    DECLARE @DId BIGINT;
    DECLARE @RId BIGINT;
    DECLARE @InitiatorCode VARCHAR(64);
    DECLARE @InteractionStatus VARCHAR(64);

    DECLARE @DealStatus VARCHAR(64);
    DECLARE @DelivererUserId BIGINT;
    DECLARE @RequesterUserId BIGINT;
    DECLARE @SenderUserId BIGINT;
    DECLARE @ReceiverUserId BIGINT;

    DECLARE @CurrentStage VARCHAR(64);
    DECLARE @CurrentSequence INT;
    DECLARE @NewSequence INT;
    DECLARE @ChangeId BIGINT;
    DECLARE @ChangedAtUtc DATETIME2(7) = SYSUTCDATETIME();
    DECLARE @NewDealStatus VARCHAR(64);

    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 3. Визначення угоди та блокування Order
        --
        -- Порядок блокувань такий самий, як в інших
        -- процедурах угоди: Order, потім CollaborativeDeal.
        --------------------------------------------------

        SELECT @InteractionContextId = interactionContextId
        FROM dbo.CollaborativeDeal
        WHERE collaborativeDealId = @CollaborativeDealId;

        IF @InteractionContextId IS NULL
            THROW 51824, N'CollaborativeDeal not found.', 1;

        EXEC dbo.AcquireInteractionIntentLocks
            @InteractionContextId = @InteractionContextId,
            @DelivererIntentId = @DId OUTPUT,
            @DeliveryRequesterIntentId = @RId OUTPUT,
            @RequestInitiatorCode = @InitiatorCode OUTPUT,
            @InteractionStatusCode = @InteractionStatus OUTPUT;

        SELECT @DelivererUserId = authorDelivererUserId
        FROM dbo.DelivererIntent
        WHERE delivererIntentId = @DId;

        SELECT @RequesterUserId = authorDeliveryRequesterUserId
        FROM dbo.DeliveryRequesterIntent
        WHERE deliveryRequesterIntentId = @RId;

        SELECT
            @DealStatus = dealExecutionStatusCode,
            @SenderUserId = senderUserId,
            @ReceiverUserId = receiverUserId
        FROM dbo.CollaborativeDeal
            WITH (UPDLOCK, HOLDLOCK)
        WHERE collaborativeDealId = @CollaborativeDealId
          AND interactionContextId = @InteractionContextId;

        IF @DealStatus IS NULL
            THROW 51824, N'CollaborativeDeal not found.', 1;

        --------------------------------------------------
        -- 4. Права виконавця
        --------------------------------------------------

        IF @ActorUserId NOT IN
           (
               @DelivererUserId,
               @RequesterUserId,
               @SenderUserId,
               @ReceiverUserId
           )
            THROW 51825, N'Actor does not participate in the deal.', 1;

        IF @NewStageCode IN ('PickedUp', 'InProgress')
           AND @ActorUserId <> @DelivererUserId
            THROW 51826, N'Only the deliverer can set this stage.', 1;

        --------------------------------------------------
        -- 5. Поточний етап
        --------------------------------------------------

        SELECT TOP (1)
            @CurrentStage = deliveryStageCode,
            @CurrentSequence = stageSequence
        FROM dbo.DealDeliveryStageChange
            WITH (UPDLOCK, HOLDLOCK)
        WHERE collaborativeDealId = @CollaborativeDealId
        ORDER BY stageSequence DESC;

        SET @NewSequence = ISNULL(@CurrentSequence, 0) + 1;

        --------------------------------------------------
        -- 6. Стан угоди
        --------------------------------------------------

        IF @InteractionStatus <> 'Mutual'
           OR (@CurrentStage IS NULL AND @DealStatus <> 'AwaitingHandover')
           OR (@CurrentStage IS NOT NULL AND @DealStatus <> 'InTransit')
            THROW 51827, N'Deal is not in delivery.', 1;

        --------------------------------------------------
        -- 7. Допустимі переходи
        --------------------------------------------------

        -- ISNULL: порівняння з NULL дало б UNKNOWN, і NOT (...) не спрацював би.
        DECLARE @From VARCHAR(64) = ISNULL(@CurrentStage, '');

        IF NOT
        (
            (@From = '' AND @NewStageCode = 'PickedUp')
            OR (@From = 'PickedUp' AND @NewStageCode IN ('InProgress', 'Problem'))
            OR (@From = 'InProgress' AND @NewStageCode = 'Problem')
            OR (@From = 'Problem' AND @NewStageCode = 'InProgress')
        )
            THROW 51828, N'Invalid delivery stage transition.', 1;

        --------------------------------------------------
        -- 8. Передача посилки: AwaitingHandover -> InTransit
        --------------------------------------------------

        IF @NewStageCode = 'PickedUp'
        BEGIN
            UPDATE dbo.CollaborativeDeal
            SET dealExecutionStatusCode = 'InTransit'
            WHERE collaborativeDealId = @CollaborativeDealId
              AND dealExecutionStatusCode = 'AwaitingHandover';

            IF @@ROWCOUNT <> 1
                THROW 51829, N'Deal handover state changed.', 1;

            SET @NewDealStatus = 'InTransit';
        END
        ELSE
            SET @NewDealStatus = @DealStatus;

        --------------------------------------------------
        -- 9. Запис переходу
        --------------------------------------------------

        INSERT INTO dbo.DealDeliveryStageChange
        (
            collaborativeDealId,
            stageSequence,
            deliveryStageCode,
            changedAtUtc,
            changedByUserId,
            problemReason
        )
        VALUES
        (
            @CollaborativeDealId,
            @NewSequence,
            @NewStageCode,
            @ChangedAtUtc,
            @ActorUserId,
            @ProblemReason
        );

        SET @ChangeId = CAST(SCOPE_IDENTITY() AS BIGINT);

        COMMIT TRANSACTION;

        SELECT
            @ChangeId AS dealDeliveryStageChangeId,
            @CollaborativeDealId AS collaborativeDealId,
            @NewSequence AS stageSequence,
            @CurrentStage AS previousDeliveryStageCode,
            @NewStageCode AS deliveryStageCode,
            @ChangedAtUtc AS changedAtUtc,
            @ActorUserId AS changedByUserId,
            @ProblemReason AS problemReason,
            @NewDealStatus AS dealExecutionStatusCode;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
GO

--------------------------------------------------
-- 6. Права backend
--------------------------------------------------

DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.DeliveryStage TO [passby_backend];
DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.DealDeliveryStageChange TO [passby_backend];
DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.vDealDeliveryStageHistory TO [passby_backend];

GRANT SELECT ON OBJECT::dbo.DeliveryStage TO [passby_backend];
GRANT SELECT ON OBJECT::dbo.vDealDeliveryStageHistory TO [passby_backend];
GRANT EXECUTE ON OBJECT::dbo.ChangeDealDeliveryStage TO [passby_backend];

-- Передача посилки фіксується лише разом із записом PickedUp.
DENY EXECUTE ON OBJECT::dbo.ConfirmDealHandover TO [passby_backend];
GO

--------------------------------------------------
-- 7. Документація об'єктів
--------------------------------------------------

DECLARE @Docs TABLE
(
    objectName SYSNAME,
    level1Type VARCHAR(16),
    parentTable SYSNAME NULL,
    description NVARCHAR(2000)
);

INSERT INTO @Docs VALUES
(N'DeliveryStage', 'TABLE', NULL,
 N'Довідник етапів посилки погодженої угоди: PickedUp (Забрана), InProgress (У процесі), Delivered (Доставлена), Problem (Проблема).'),
(N'DealDeliveryStageChange', 'TABLE', NULL,
 N'Append-only журнал переходів етапів доставки CollaborativeDeal: етап, порядковий номер, час UTC, виконавець, причина проблеми. Поточний етап — запис з найбільшим stageSequence. Змінюється лише через ChangeDealDeliveryStage та процедуру завершення доставки. Геолокація не зберігається.'),
(N'vDealDeliveryStageHistory', 'VIEW', NULL,
 N'Журнал етапів доставки з попереднім етапом (previousDeliveryStageCode) та ознакою поточного запису (isCurrent).'),
(N'ChangeDealDeliveryStage', 'PROCEDURE', NULL,
 N'Зміна етапу доставки учасником угоди. PickedUp (кур''єр, AwaitingHandover -> InTransit), InProgress (кур''єр), Problem (будь-який учасник, причина обов''язкова), Problem -> InProgress (кур''єр). Delivered встановлює лише взаємне підтвердження завершення. Помилки 51821-51829.'),
(N'TR_DealDeliveryStageChange_AppendOnly', 'TRIGGER', N'DealDeliveryStageChange',
 N'Забороняє UPDATE та DELETE журналу етапів доставки (51830).');

DECLARE @Name SYSNAME, @Type VARCHAR(16), @Parent SYSNAME, @Description NVARCHAR(2000);

DECLARE docs CURSOR LOCAL FAST_FORWARD FOR
    SELECT objectName, level1Type, parentTable, description FROM @Docs;

OPEN docs;
FETCH NEXT FROM docs INTO @Name, @Type, @Parent, @Description;

WHILE @@FETCH_STATUS = 0
BEGIN
    DECLARE @L1Type VARCHAR(16) = CASE WHEN @Type = 'TRIGGER' THEN 'TABLE' ELSE @Type END;
    DECLARE @L1Name SYSNAME = CASE WHEN @Type = 'TRIGGER' THEN @Parent ELSE @Name END;
    DECLARE @L2Type VARCHAR(16) = CASE WHEN @Type = 'TRIGGER' THEN 'TRIGGER' END;
    DECLARE @L2Name SYSNAME = CASE WHEN @Type = 'TRIGGER' THEN @Name END;

    IF EXISTS
    (
        SELECT 1 FROM sys.extended_properties
        WHERE major_id = OBJECT_ID(N'dbo.' + QUOTENAME(@Name))
          AND minor_id = 0 AND name = N'MS_Description'
    )
        EXEC sys.sp_updateextendedproperty
            @name = N'MS_Description', @value = @Description,
            @level0type = N'SCHEMA', @level0name = N'dbo',
            @level1type = @L1Type, @level1name = @L1Name,
            @level2type = @L2Type, @level2name = @L2Name;
    ELSE
        EXEC sys.sp_addextendedproperty
            @name = N'MS_Description', @value = @Description,
            @level0type = N'SCHEMA', @level0name = N'dbo',
            @level1type = @L1Type, @level1name = @L1Name,
            @level2type = @L2Type, @level2name = @L2Name;

    FETCH NEXT FROM docs INTO @Name, @Type, @Parent, @Description;
END;

CLOSE docs;
DEALLOCATE docs;
GO

SELECT N'Migration 2026-11-28 (02) DeliveryStages applied.' AS result;
GO
