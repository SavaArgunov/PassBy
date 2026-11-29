/*
PassBy | Migration 2026-11-28 (03) | Результат завершення доставки

Потребує PassBy_Migration_2026-11-28_02_DeliveryStages.sql.
Запускати від імені dbo у базі PassBy (sqlcmd: -I -b, або SSMS).
Скрипт ідемпотентний: повторний запуск не змінює результат.

Що додає:
    DealCompletionConfirmation       — підтвердження вручення посилки кожною
                                       зі сторін угоди: сторона, хто підтвердив,
                                       час отримання підтвердження. Не більше
                                       одного підтвердження від сторони.
    vDealDeliveryCompletion          — стан завершення доставки угоди.
    ConfirmDealDeliveryCompletion    — підтвердження завершення стороною.

Підсумковий результат доставки не дублюється окремою таблицею:
    коли підтвердили обидві сторони, процедура атомарно
    1) додає фінальний етап Delivered у DealDeliveryStageChange
       (час завершення, останній підтверджувач),
    2) переводить угоду InTransit -> AwaitingPayout.
    Виплата винагороди (AwaitingPayout -> Fulfilled) — окремий процес.

Сторони підтвердження:
    Deliverer          — кур'єр (backend перевіряє код доставки від отримувача);
    DeliveryRequester  — замовник або отримувач посилки, якщо це третя особа.

Правила:
    1. Підтверджувати можна, поки угода InTransit, а поточний етап
       PickedUp або InProgress. Під час Problem підтвердження заборонено.
    2. Повторне підтвердження тієї ж сторони нічого не змінює
       (wasRecorded = 0).
    3. Підтвердження однієї сторони не завершує доставку.

Права backend:
    журнал підтверджень змінюється лише через процедуру;
    ConfirmDealDelivery більше не виконується backend напряму.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF DB_NAME() <> N'PassBy'
    THROW 51840, N'Invalid target database.', 1;

IF OBJECT_ID(N'dbo.ChangeDealDeliveryStage', N'P') IS NULL
   OR OBJECT_ID(N'dbo.DealDeliveryStageChange', N'U') IS NULL
    THROW 51840, N'Expected migration 2026-11-28 (02) is missing.', 1;

IF DATABASE_PRINCIPAL_ID(N'passby_backend') IS NULL
    THROW 51840, N'Expected backend principal missing.', 1;
GO

--------------------------------------------------
-- 1. Підтвердження сторін
--------------------------------------------------

IF OBJECT_ID(N'dbo.DealCompletionConfirmation', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.DealCompletionConfirmation
    (
        collaborativeDealId BIGINT NOT NULL,

        partyCode VARCHAR(64) NOT NULL,

        confirmedByUserId BIGINT NOT NULL,

        confirmedAtUtc DATETIME2(7) NOT NULL
            CONSTRAINT DF_DealCompletionConfirmation_ConfirmedAtUtc
            DEFAULT (SYSUTCDATETIME()),

        -- Одна сторона підтверджує завершення лише один раз.
        CONSTRAINT PK_DealCompletionConfirmation
            PRIMARY KEY (collaborativeDealId, partyCode),

        CONSTRAINT FK_DealCompletionConfirmation_Deal
            FOREIGN KEY (collaborativeDealId)
            REFERENCES dbo.CollaborativeDeal (collaborativeDealId),

        CONSTRAINT FK_DealCompletionConfirmation_ConfirmedBy
            FOREIGN KEY (confirmedByUserId)
            REFERENCES dbo.UserAccount (userId),

        CONSTRAINT CK_DealCompletionConfirmation_Party
            CHECK (partyCode IN ('Deliverer', 'DeliveryRequester'))
    );
END;
GO

CREATE OR ALTER TRIGGER dbo.TR_DealCompletionConfirmation_AppendOnly
ON dbo.DealCompletionConfirmation
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM deleted)
        THROW 51850,
            N'Completion confirmations are append-only.',
            1;
END;
GO

--------------------------------------------------
-- 2. Відновлення етапу Delivered для вже доставлених угод
--
-- Угоди, які пройшли ConfirmDealDelivery до цієї міграції,
-- отримують фінальний етап від імені кур'єра з часом переходу
-- в AwaitingPayout. Підтвердження сторін для них невідомі
-- й не вигадуються.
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
    ISNULL(last.stageSequence, 0) + 1,
    'Delivered',
    COALESCE(
        (
            SELECT MIN(v.validFrom)
            FROM dbo.CollaborativeDeal
                FOR SYSTEM_TIME ALL AS v
            WHERE v.collaborativeDealId = cd.collaborativeDealId
              AND v.dealExecutionStatusCode = 'AwaitingPayout'
        ),
        cd.validFrom
    ),
    d.authorDelivererUserId,
    NULL
FROM dbo.CollaborativeDeal AS cd
INNER JOIN dbo.InteractionContext AS ic
    ON ic.interactionContextId = cd.interactionContextId
INNER JOIN dbo.DelivererIntent AS d
    ON d.delivererIntentId = ic.delivererIntentId
OUTER APPLY
(
    SELECT MAX(s.stageSequence) AS stageSequence
    FROM dbo.DealDeliveryStageChange AS s
    WHERE s.collaborativeDealId = cd.collaborativeDealId
) AS last
WHERE cd.dealExecutionStatusCode IN ('AwaitingPayout', 'Fulfilled')
  AND NOT EXISTS
  (
      SELECT 1
      FROM dbo.DealDeliveryStageChange AS s
      WHERE s.collaborativeDealId = cd.collaborativeDealId
        AND s.deliveryStageCode = 'Delivered'
  );
GO

--------------------------------------------------
-- 3. Стан завершення доставки
--------------------------------------------------

CREATE OR ALTER VIEW dbo.vDealDeliveryCompletion
AS
SELECT
    cd.collaborativeDealId,
    cd.dealExecutionStatusCode,

    dc.confirmedByUserId AS delivererConfirmedByUserId,
    dc.confirmedAtUtc AS delivererConfirmedAtUtc,

    rc.confirmedByUserId AS deliveryRequesterConfirmedByUserId,
    rc.confirmedAtUtc AS deliveryRequesterConfirmedAtUtc,

    delivered.changedAtUtc AS completedAtUtc,

    CAST(CASE WHEN delivered.changedAtUtc IS NOT NULL THEN 1 ELSE 0 END AS BIT)
        AS isCompleted,

    CASE
        WHEN delivered.changedAtUtc IS NOT NULL THEN 'Completed'
        WHEN dc.confirmedAtUtc IS NOT NULL THEN 'AwaitingDeliveryRequester'
        WHEN rc.confirmedAtUtc IS NOT NULL THEN 'AwaitingDeliverer'
        ELSE 'NotConfirmed'
    END AS completionStatusCode
FROM dbo.CollaborativeDeal AS cd
LEFT JOIN dbo.DealCompletionConfirmation AS dc
    ON dc.collaborativeDealId = cd.collaborativeDealId
   AND dc.partyCode = 'Deliverer'
LEFT JOIN dbo.DealCompletionConfirmation AS rc
    ON rc.collaborativeDealId = cd.collaborativeDealId
   AND rc.partyCode = 'DeliveryRequester'
LEFT JOIN dbo.DealDeliveryStageChange AS delivered
    ON delivered.collaborativeDealId = cd.collaborativeDealId
   AND delivered.deliveryStageCode = 'Delivered';
GO

--------------------------------------------------
-- 4. Підтвердження завершення
--------------------------------------------------

CREATE OR ALTER PROCEDURE dbo.ConfirmDealDeliveryCompletion
    @CollaborativeDealId BIGINT,
    @ActorUserId BIGINT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    /*
        Підтвердження вручення посилки стороною угоди.

        Сторона Deliverer      — кур'єр.
        Сторона DeliveryRequester — замовник або отримувач.

        Друге підтвердження завершує доставку:
        етап Delivered + InTransit -> AwaitingPayout.
        Перевірку коду доставки виконує backend.
    */

    IF @CollaborativeDealId IS NULL
       OR @ActorUserId IS NULL
        THROW 51841, N'Invalid completion parameters.', 1;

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

    DECLARE @PartyCode VARCHAR(64);
    DECLARE @CurrentStage VARCHAR(64);
    DECLARE @CurrentSequence INT;
    DECLARE @Now DATETIME2(7) = SYSUTCDATETIME();
    DECLARE @WasRecorded BIT = 0;
    DECLARE @IsCompleted BIT = 0;

    BEGIN TRY
        BEGIN TRANSACTION;

        --------------------------------------------------
        -- 1. Угода, блокування Order та угоди
        --------------------------------------------------

        SELECT @InteractionContextId = interactionContextId
        FROM dbo.CollaborativeDeal
        WHERE collaborativeDealId = @CollaborativeDealId;

        IF @InteractionContextId IS NULL
            THROW 51842, N'CollaborativeDeal not found.', 1;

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
            THROW 51842, N'CollaborativeDeal not found.', 1;

        --------------------------------------------------
        -- 2. Сторона підтвердження
        --------------------------------------------------

        IF @ActorUserId NOT IN
           (@DelivererUserId, @RequesterUserId, @SenderUserId, @ReceiverUserId)
            THROW 51843, N'Actor does not participate in the deal.', 1;

        SET @PartyCode =
            CASE
                WHEN @ActorUserId = @DelivererUserId THEN 'Deliverer'
                WHEN @ActorUserId IN (@RequesterUserId, @ReceiverUserId) THEN 'DeliveryRequester'
                ELSE NULL
            END;

        IF @PartyCode IS NULL
            THROW 51844, N'Only the deliverer, the requester or the receiver can confirm delivery.', 1;

        --------------------------------------------------
        -- 3. Поточний етап
        --------------------------------------------------

        SELECT TOP (1)
            @CurrentStage = deliveryStageCode,
            @CurrentSequence = stageSequence
        FROM dbo.DealDeliveryStageChange
            WITH (UPDLOCK, HOLDLOCK)
        WHERE collaborativeDealId = @CollaborativeDealId
        ORDER BY stageSequence DESC;

        --------------------------------------------------
        -- 4. Повторні запити
        --
        -- Повторне підтвердження сторони або підтвердження
        -- вже завершеної доставки нічого не змінює.
        --------------------------------------------------

        IF ISNULL(@CurrentStage, '') <> 'Delivered'
           AND NOT EXISTS
           (
               SELECT 1
               FROM dbo.DealCompletionConfirmation
                   WITH (UPDLOCK, HOLDLOCK)
               WHERE collaborativeDealId = @CollaborativeDealId
                 AND partyCode = @PartyCode
           )
        BEGIN
            --------------------------------------------------
            -- 5. Стан доставки
            --------------------------------------------------

            IF @InteractionStatus <> 'Mutual'
               OR @DealStatus <> 'InTransit'
                THROW 51845, N'Deal is not in delivery.', 1;

            IF ISNULL(@CurrentStage, '') = 'Problem'
                THROW 51846, N'Resolve the reported problem before confirming delivery.', 1;

            IF ISNULL(@CurrentStage, '') NOT IN ('PickedUp', 'InProgress')
                THROW 51847, N'Parcel has not been picked up.', 1;

            --------------------------------------------------
            -- 6. Запис підтвердження
            --------------------------------------------------

            INSERT INTO dbo.DealCompletionConfirmation
                (collaborativeDealId, partyCode, confirmedByUserId, confirmedAtUtc)
            VALUES
                (@CollaborativeDealId, @PartyCode, @ActorUserId, @Now);

            SET @WasRecorded = 1;

            --------------------------------------------------
            -- 7. Завершення після підтвердження обох сторін
            --------------------------------------------------

            IF (SELECT COUNT(*) FROM dbo.DealCompletionConfirmation
                WHERE collaborativeDealId = @CollaborativeDealId) = 2
            BEGIN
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
                    @CurrentSequence + 1,
                    'Delivered',
                    @Now,
                    @ActorUserId,
                    NULL
                );

                UPDATE dbo.CollaborativeDeal
                SET dealExecutionStatusCode = 'AwaitingPayout'
                WHERE collaborativeDealId = @CollaborativeDealId
                  AND dealExecutionStatusCode = 'InTransit';

                IF @@ROWCOUNT <> 1
                    THROW 51848, N'Deal delivery state changed.', 1;

                SET @DealStatus = 'AwaitingPayout';
            END;
        END;

        IF EXISTS
        (
            SELECT 1 FROM dbo.DealDeliveryStageChange
            WHERE collaborativeDealId = @CollaborativeDealId
              AND deliveryStageCode = 'Delivered'
        )
            SET @IsCompleted = 1;

        COMMIT TRANSACTION;

        SELECT
            @CollaborativeDealId AS collaborativeDealId,
            @PartyCode AS partyCode,
            @WasRecorded AS wasRecorded,
            @IsCompleted AS isCompleted,
            @DealStatus AS dealExecutionStatusCode;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        THROW;
    END CATCH;
END;
GO

--------------------------------------------------
-- 5. Права backend
--------------------------------------------------

DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.DealCompletionConfirmation TO [passby_backend];
DENY INSERT, UPDATE, DELETE ON OBJECT::dbo.vDealDeliveryCompletion TO [passby_backend];

GRANT SELECT ON OBJECT::dbo.vDealDeliveryCompletion TO [passby_backend];
GRANT EXECUTE ON OBJECT::dbo.ConfirmDealDeliveryCompletion TO [passby_backend];

-- Вручення посилки фіксується лише взаємним підтвердженням сторін.
DENY EXECUTE ON OBJECT::dbo.ConfirmDealDelivery TO [passby_backend];
GO

--------------------------------------------------
-- 6. Документація об'єктів
--------------------------------------------------

DECLARE @Docs TABLE
(
    objectName SYSNAME,
    level1Type VARCHAR(16),
    parentTable SYSNAME NULL,
    description NVARCHAR(2000)
);

INSERT INTO @Docs VALUES
(N'DealCompletionConfirmation', 'TABLE', NULL,
 N'Підтвердження вручення посилки сторонами CollaborativeDeal: Deliverer (кур''єр) та DeliveryRequester (замовник або отримувач), хто й коли підтвердив. PK (угода, сторона) виключає повторні підтвердження. Append-only, змінюється лише через ConfirmDealDeliveryCompletion.'),
(N'vDealDeliveryCompletion', 'VIEW', NULL,
 N'Стан завершення доставки угоди: підтвердження кожної сторони, час завершення (етап Delivered), completionStatusCode: NotConfirmed, AwaitingDeliverer, AwaitingDeliveryRequester, Completed.'),
(N'ConfirmDealDeliveryCompletion', 'PROCEDURE', NULL,
 N'Підтвердження вручення посилки стороною угоди. Дозволено, поки угода InTransit і поточний етап PickedUp або InProgress. Повтор нічого не змінює (wasRecorded = 0). Друге підтвердження атомарно додає етап Delivered і переводить угоду в AwaitingPayout. Помилки 51841-51848.'),
(N'TR_DealCompletionConfirmation_AppendOnly', 'TRIGGER', N'DealCompletionConfirmation',
 N'Забороняє UPDATE та DELETE підтверджень завершення доставки (51850).');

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

SELECT N'Migration 2026-11-28 (03) DeliveryCompletion applied.' AS result;
GO
