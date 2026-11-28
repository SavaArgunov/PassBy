/*
PassBy | Migration 2026-11-28 (01) | Учасники CollaborativeDeal

Потребує міграцій 2026-11-24 та 2026-11-25.
Запускати від імені dbo у базі PassBy (sqlcmd: -I -b, або SSMS).
Скрипт ідемпотентний: повторний запуск не змінює результат.

Що додає:
    TR_CollaborativeDeal_Participants — структурні правила учасників угоди,
    які раніше перевірялися лише неявно (SendUserMessage вважає, що замовник
    є відправником або отримувачем посилки):
        1. Замовник (автор DeliveryRequesterIntent) є відправником
           або отримувачем посилки.
        2. Кур'єр (автор DelivererIntent) не є ані відправником,
           ані отримувачем.
        3. Новий відправник/отримувач не може мати заблокований акаунт.

Умови угоди, їх редакції та незмінність після погодження вже забезпечують
CreateCollaborativeDeal, UpdateCollaborativeDealDraft, AcceptCollaborativeDeal
і TR_CollaborativeDeal_ImmutableFinalStates; цей скрипт їх не змінює.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF DB_NAME() <> N'PassBy'
    THROW 51800, N'Invalid target database.', 1;

IF OBJECT_ID(N'dbo.CollaborativeDeal', N'U') IS NULL
   OR COL_LENGTH(N'dbo.CollaborativeDeal', N'lastProposedByUserId') IS NULL
   OR OBJECT_ID(N'dbo.CloseInteractionContext', N'P') IS NULL
    THROW 51800, N'Expected migrations 2026-11-24 and 2026-11-25 are missing.', 1;

-- Наявні угоди мають відповідати новим правилам, інакше тригер
-- заблокує будь-яку подальшу зміну їхнього стану.
IF EXISTS
(
    SELECT 1
    FROM dbo.CollaborativeDeal AS cd
    INNER JOIN dbo.InteractionContext AS ic
        ON ic.interactionContextId = cd.interactionContextId
    INNER JOIN dbo.DelivererIntent AS d
        ON d.delivererIntentId = ic.delivererIntentId
    INNER JOIN dbo.DeliveryRequesterIntent AS r
        ON r.deliveryRequesterIntentId = ic.deliveryRequesterIntentId
    WHERE r.authorDeliveryRequesterUserId NOT IN (cd.senderUserId, cd.receiverUserId)
       OR d.authorDelivererUserId IN (cd.senderUserId, cd.receiverUserId)
)
    THROW 51800, N'Existing deals violate participant rules; manual data migration is required.', 1;
GO

CREATE OR ALTER TRIGGER dbo.TR_CollaborativeDeal_Participants
ON dbo.CollaborativeDeal
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        RETURN;

    --------------------------------------------------
    -- 1. Замовник є відправником або отримувачем
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.InteractionContext AS ic
            ON ic.interactionContextId = i.interactionContextId
        INNER JOIN dbo.DeliveryRequesterIntent AS r
            ON r.deliveryRequesterIntentId = ic.deliveryRequesterIntentId
        WHERE r.authorDeliveryRequesterUserId
            NOT IN (i.senderUserId, i.receiverUserId)
    )
        THROW 51801,
            N'Delivery requester must be the sender or the receiver.',
            1;

    --------------------------------------------------
    -- 2. Кур'єр не є стороною передачі посилки
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        INNER JOIN dbo.InteractionContext AS ic
            ON ic.interactionContextId = i.interactionContextId
        INNER JOIN dbo.DelivererIntent AS d
            ON d.delivererIntentId = ic.delivererIntentId
        WHERE d.authorDelivererUserId
            IN (i.senderUserId, i.receiverUserId)
    )
        THROW 51802,
            N'Deliverer cannot be the sender or the receiver.',
            1;

    --------------------------------------------------
    -- 3. Нові учасники не заблоковані
    --
    -- Перевіряються лише щойно призначені користувачі:
    -- блокування акаунта після укладання угоди
    -- не повинно блокувати її виконання.
    --------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        LEFT JOIN deleted AS d
            ON d.collaborativeDealId = i.collaborativeDealId
        INNER JOIN dbo.UserAccount AS u
            ON u.userId IN (i.senderUserId, i.receiverUserId)
        WHERE u.isBlocked = 1
          AND
          (
              d.collaborativeDealId IS NULL
              OR u.userId NOT IN (d.senderUserId, d.receiverUserId)
          )
    )
        THROW 51803,
            N'Sender or receiver account is blocked.',
            1;
END;
GO

DECLARE @Description SQL_VARIANT =
    N'AFTER INSERT, UPDATE для CollaborativeDeal. Замовник повинен бути відправником або отримувачем посилки (51801), кур''єр не може бути жодним із них (51802), щойно призначений відправник/отримувач не може бути заблокованим (51803). Доповнює TR_CollaborativeDeal_ImmutableFinalStates і не змінює умови угоди.';

IF EXISTS
(
    SELECT 1
    FROM sys.extended_properties
    WHERE major_id = OBJECT_ID(N'dbo.TR_CollaborativeDeal_Participants')
      AND minor_id = 0
      AND name = N'MS_Description'
)
    EXEC sys.sp_updateextendedproperty
        @name = N'MS_Description', @value = @Description,
        @level0type = N'SCHEMA', @level0name = N'dbo',
        @level1type = N'TABLE', @level1name = N'CollaborativeDeal',
        @level2type = N'TRIGGER', @level2name = N'TR_CollaborativeDeal_Participants';
ELSE
    EXEC sys.sp_addextendedproperty
        @name = N'MS_Description', @value = @Description,
        @level0type = N'SCHEMA', @level0name = N'dbo',
        @level1type = N'TABLE', @level1name = N'CollaborativeDeal',
        @level2type = N'TRIGGER', @level2name = N'TR_CollaborativeDeal_Participants';
GO

SELECT N'Migration 2026-11-28 (01) DealParticipants applied.' AS result;
GO
