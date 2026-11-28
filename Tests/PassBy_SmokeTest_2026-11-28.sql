/*
PassBy | Smoke tests 2026-11-28
Run AFTER PassBy_Migration_2026-11-28_* as dbo / principal allowed to
EXECUTE AS passby_backend (sqlcmd: -I -b).
Self-contained: creates its own users, Orders, interaction and deal inside
one transaction and rolls everything back. Identity counters can advance.
Covers successful paths and backend permissions; rejected transitions,
foreign users and repeated requests are covered by API checks.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

IF DB_NAME() <> N'PassBy' THROW 51950, N'Invalid target database.', 1;
IF @@TRANCOUNT <> 0 THROW 51951, N'An active transaction already exists.', 1;

DECLARE @Impersonated BIT = 0;

DECLARE @Courier BIGINT, @Requester BIGINT, @Receiver BIGINT;
DECLARE @DId BIGINT, @RId BIGINT, @ShipmentId BIGINT, @Ic BIGINT, @DealId BIGINT;
DECLARE @Departure DATETIME2(7) = DATEADD(DAY, 7, SYSUTCDATETIME());

DECLARE @D TABLE (delivererIntentId BIGINT, orderStatusCode VARCHAR(64));
DECLARE @R TABLE (participantOrderId BIGINT, orderStatusCode VARCHAR(64));
DECLARE @Deal TABLE (collaborativeDealId BIGINT, dealExecutionStatusCode VARCHAR(64));
DECLARE @Stage TABLE
(
    dealDeliveryStageChangeId BIGINT, collaborativeDealId BIGINT, stageSequence INT,
    previousDeliveryStageCode VARCHAR(64), deliveryStageCode VARCHAR(64), changedAtUtc DATETIME2(7),
    changedByUserId BIGINT, problemReason NVARCHAR(1000), dealExecutionStatusCode VARCHAR(64)
);

BEGIN TRY
    BEGIN TRANSACTION;

    --------------------------------------------------
    -- Фікстури (dbo)
    --------------------------------------------------

    DECLARE @Cred TABLE (credentialId BIGINT);
    DECLARE @Users TABLE (n INT IDENTITY(1,1), userId BIGINT);

    INSERT INTO dbo.PasswordCredential (passwordHash, createdAtUtc, changedAtUtc)
    OUTPUT inserted.credentialId INTO @Cred
    VALUES (N'smoke', SYSUTCDATETIME(), SYSUTCDATETIME()),
           (N'smoke', SYSUTCDATETIME(), SYSUTCDATETIME()),
           (N'smoke', SYSUTCDATETIME(), SYSUTCDATETIME());

    INSERT INTO dbo.UserAccount (credentialId, emailAddress, phoneNumber, registeredAtUtc, isBlocked)
    SELECT credentialId, CONCAT(N'smoke-1128-', credentialId, N'@test.local'), N'+380000000000', SYSUTCDATETIME(), 0
    FROM @Cred;

    INSERT INTO @Users (userId)
    SELECT u.userId FROM dbo.UserAccount AS u
    INNER JOIN @Cred AS c ON c.credentialId = u.credentialId
    ORDER BY u.userId;

    SELECT @Courier = userId FROM @Users WHERE n = 1;
    SELECT @Requester = userId FROM @Users WHERE n = 2;
    SELECT @Receiver = userId FROM @Users WHERE n = 3;

    INSERT INTO dbo.Deliverer (userId, registeredAtUtc, isBlocked) VALUES (@Courier, SYSUTCDATETIME(), 0);
    INSERT INTO dbo.DeliveryRequester (userId, registeredAtUtc, isBlocked) VALUES (@Requester, SYSUTCDATETIME(), 0);

    EXECUTE AS USER = 'passby_backend';
    SET @Impersonated = 1;

    INSERT INTO @D
    EXEC dbo.CreateDelivererOrder
        @AuthorDelivererUserId = @Courier,
        @StartLatitude = 49.9935, @StartLongitude = 36.2304,
        @EndLatitude = 50.4501, @EndLongitude = 30.5234,
        @DepartureTimeAtUtc = @Departure,
        @AvailableMaxWeight = 10,
        @SaveAsDraft = 0;
    SELECT @DId = delivererIntentId FROM @D;

    DECLARE @Ignore TABLE (a BIGINT, b VARCHAR(64), c VARCHAR(64), d BIT);
    INSERT INTO @Ignore
    EXEC dbo.SetDelivererOrderStatus @OrderId = @DId, @ActorUserId = @Courier, @NewStatusCode = 'Published';

    INSERT INTO dbo.DeliveryRequesterShipment
        (ownerDeliveryRequesterUserId, shipmentName, shipmentWeight, shipmentLength, shipmentDepth, shipmentHeight)
    VALUES (@Requester, N'Smoke parcel', 1, 10, 10, 10);
    SET @ShipmentId = CAST(SCOPE_IDENTITY() AS BIGINT);

    INSERT INTO @R
    EXEC dbo.CreateDeliveryRequesterOrder
        @AuthorDeliveryRequesterUserId = @Requester,
        @DeliveryRequesterShipmentId = @ShipmentId,
        @ReceivingLatitude = 49.9935, @ReceivingLongitude = 36.2304,
        @DestinationLatitude = 50.4501, @DestinationLongitude = 30.5234,
        @SaveAsDraft = 0;
    SELECT @RId = participantOrderId FROM @R;

    -- Процедури взаємодії виконуються без INSERT-EXEC: вони мають власний ROLLBACK.
    EXEC dbo.CreateInteractionContext
        @RequestInitiatorCode = 'DeliveryRequester',
        @InitiatorUserId = @Requester,
        @TargetOrderId = @DId,
        @InitiatorOrderId = @RId;

    SELECT @Ic = interactionContextId
    FROM dbo.InteractionContext
    WHERE delivererIntentId = @DId AND deliveryRequesterIntentId = @RId;

    EXEC dbo.AcceptInteractionContext @InteractionContextId = @Ic, @ResponderUserId = @Courier;

    IF NOT EXISTS (SELECT 1 FROM dbo.InteractionContext WHERE interactionContextId = @Ic AND interactionStatusCode = 'Mutual')
        THROW 51952, N'Fixture: interaction is not Mutual.', 1;

    --------------------------------------------------
    -- 01. Учасники угоди: замовник-відправник, отримувач — третя особа
    --------------------------------------------------

    INSERT INTO @Deal
    EXEC dbo.CreateCollaborativeDeal
        @InteractionContextId = @Ic, @ActorUserId = @Requester,
        @ReceivingLatitude = 49.9935, @ReceivingLongitude = 36.2304,
        @DestinationLatitude = 50.4501, @DestinationLongitude = 30.5234,
        @FinalPriceWithoutCommission = 300,
        @SenderUserId = @Requester, @ReceiverUserId = @Receiver;
    SELECT @DealId = collaborativeDealId FROM @Deal;

    IF NOT EXISTS (SELECT 1 FROM dbo.vCollaborativeDealDetails
                   WHERE collaborativeDealId = @DealId AND senderUserId = @Requester
                     AND receiverUserId = @Receiver AND dealExecutionStatusCode = 'Draft')
        THROW 51953, N'01: deal with third-party receiver was not created.', 1;
    SELECT 'PASS' AS result, '01 Deal with third-party receiver accepted by participant trigger' AS test;

    DECLARE @Accept TABLE (collaborativeDealId BIGINT, termsRevision BIGINT, lastProposedByUserId BIGINT,
                           agreedAtUtc DATETIME2(7), dealExecutionStatusCode VARCHAR(64));
    INSERT INTO @Accept
    EXEC dbo.AcceptCollaborativeDeal
        @CollaborativeDealId = @DealId, @ActorUserId = @Courier, @ExpectedTermsRevision = 1,
        @PickupConfirmationTokenEncrypted = 0x01, @DeliveryConfirmationTokenEncrypted = 0x02;

    IF NOT EXISTS (SELECT 1 FROM dbo.vCollaborativeDealDetails
                   WHERE collaborativeDealId = @DealId AND isAgreed = 1
                     AND delivererAccepted = 1 AND deliveryRequesterAccepted = 1
                     AND dealExecutionStatusCode = 'AwaitingHandover')
        THROW 51954, N'01: deal was not agreed by both parties.', 1;
    SELECT 'PASS' AS result, '01 Deal agreed by both parties' AS test;

    --------------------------------------------------
    -- 02. Етапи доставки
    --------------------------------------------------

    IF HAS_PERMS_BY_NAME(N'dbo.DealDeliveryStageChange', N'OBJECT', N'INSERT') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.DealDeliveryStageChange', N'OBJECT', N'UPDATE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.DealDeliveryStageChange', N'OBJECT', N'DELETE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.ConfirmDealHandover', N'OBJECT', N'EXECUTE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.ChangeDealDeliveryStage', N'OBJECT', N'EXECUTE') <> 1
       OR HAS_PERMS_BY_NAME(N'dbo.vDealDeliveryStageHistory', N'OBJECT', N'SELECT') <> 1
        THROW 51960, N'02: unexpected backend permissions.', 1;
    SELECT 'PASS' AS result, '02 Stage journal is writable only through procedures' AS test;

    INSERT INTO @Stage
    EXEC dbo.ChangeDealDeliveryStage @CollaborativeDealId = @DealId, @ActorUserId = @Courier, @NewStageCode = 'PickedUp';

    IF NOT EXISTS (SELECT 1 FROM @Stage WHERE deliveryStageCode = 'PickedUp' AND stageSequence = 1
                     AND previousDeliveryStageCode IS NULL AND dealExecutionStatusCode = 'InTransit')
       OR NOT EXISTS (SELECT 1 FROM dbo.CollaborativeDeal WHERE collaborativeDealId = @DealId
                      AND dealExecutionStatusCode = 'InTransit')
        THROW 51961, N'02: PickedUp did not move the deal to InTransit.', 1;
    SELECT 'PASS' AS result, '02 PickedUp: AwaitingHandover -> InTransit' AS test;

    INSERT INTO @Stage
    EXEC dbo.ChangeDealDeliveryStage @CollaborativeDealId = @DealId, @ActorUserId = @Courier, @NewStageCode = 'InProgress';

    INSERT INTO @Stage
    EXEC dbo.ChangeDealDeliveryStage @CollaborativeDealId = @DealId, @ActorUserId = @Receiver,
        @NewStageCode = 'Problem', @ProblemReason = N'  Отримувач не на зв''язку  ';

    IF NOT EXISTS (SELECT 1 FROM dbo.DealDeliveryStageChange
                   WHERE collaborativeDealId = @DealId AND stageSequence = 3 AND deliveryStageCode = 'Problem'
                     AND changedByUserId = @Receiver AND problemReason = N'Отримувач не на зв''язку')
        THROW 51962, N'02: Problem with reason by third-party receiver was not stored.', 1;
    SELECT 'PASS' AS result, '02 Problem stores actor and trimmed reason' AS test;

    INSERT INTO @Stage
    EXEC dbo.ChangeDealDeliveryStage @CollaborativeDealId = @DealId, @ActorUserId = @Courier, @NewStageCode = 'InProgress';

    IF (SELECT COUNT(*) FROM dbo.vDealDeliveryStageHistory WHERE collaborativeDealId = @DealId) <> 4
       OR NOT EXISTS (SELECT 1 FROM dbo.vDealDeliveryStageHistory
                      WHERE collaborativeDealId = @DealId AND stageSequence = 4 AND isCurrent = 1
                        AND deliveryStageCode = 'InProgress' AND previousDeliveryStageCode = 'Problem'
                        AND problemReason IS NULL)
       OR (SELECT COUNT(*) FROM dbo.vDealDeliveryStageHistory WHERE collaborativeDealId = @DealId AND isCurrent = 1) <> 1
        THROW 51963, N'02: stage history view is inconsistent.', 1;
    SELECT 'PASS' AS result, '02 History: PickedUp -> InProgress -> Problem -> InProgress' AS test;

    --------------------------------------------------
    -- 03. Завершення доставки
    --------------------------------------------------

    IF HAS_PERMS_BY_NAME(N'dbo.DealCompletionConfirmation', N'OBJECT', N'INSERT') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.DealCompletionConfirmation', N'OBJECT', N'UPDATE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.DealCompletionConfirmation', N'OBJECT', N'DELETE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.ConfirmDealDelivery', N'OBJECT', N'EXECUTE') <> 0
       OR HAS_PERMS_BY_NAME(N'dbo.ConfirmDealDeliveryCompletion', N'OBJECT', N'EXECUTE') <> 1
       OR HAS_PERMS_BY_NAME(N'dbo.vDealDeliveryCompletion', N'OBJECT', N'SELECT') <> 1
        THROW 51970, N'03: unexpected backend permissions.', 1;
    SELECT 'PASS' AS result, '03 Completion is writable only through procedures' AS test;

    DECLARE @Completion TABLE (collaborativeDealId BIGINT, partyCode VARCHAR(64), wasRecorded BIT,
                               isCompleted BIT, dealExecutionStatusCode VARCHAR(64));

    INSERT INTO @Completion
    EXEC dbo.ConfirmDealDeliveryCompletion @CollaborativeDealId = @DealId, @ActorUserId = @Courier;

    IF NOT EXISTS (SELECT 1 FROM @Completion WHERE partyCode = 'Deliverer' AND wasRecorded = 1 AND isCompleted = 0
                     AND dealExecutionStatusCode = 'InTransit')
       OR NOT EXISTS (SELECT 1 FROM dbo.vDealDeliveryCompletion WHERE collaborativeDealId = @DealId
                        AND completionStatusCode = 'AwaitingDeliveryRequester' AND delivererConfirmedByUserId = @Courier
                        AND delivererConfirmedAtUtc IS NOT NULL AND deliveryRequesterConfirmedAtUtc IS NULL)
        THROW 51971, N'03: one-sided confirmation completed the delivery.', 1;
    SELECT 'PASS' AS result, '03 One-sided confirmation keeps InTransit' AS test;

    DELETE FROM @Completion;
    INSERT INTO @Completion
    EXEC dbo.ConfirmDealDeliveryCompletion @CollaborativeDealId = @DealId, @ActorUserId = @Courier;

    IF NOT EXISTS (SELECT 1 FROM @Completion WHERE wasRecorded = 0 AND isCompleted = 0)
       OR (SELECT COUNT(*) FROM dbo.DealCompletionConfirmation WHERE collaborativeDealId = @DealId) <> 1
        THROW 51972, N'03: repeated confirmation was recorded twice.', 1;
    SELECT 'PASS' AS result, '03 Repeated confirmation is ignored' AS test;

    DELETE FROM @Completion;
    INSERT INTO @Completion
    EXEC dbo.ConfirmDealDeliveryCompletion @CollaborativeDealId = @DealId, @ActorUserId = @Receiver;

    IF NOT EXISTS (SELECT 1 FROM @Completion WHERE partyCode = 'DeliveryRequester' AND wasRecorded = 1
                     AND isCompleted = 1 AND dealExecutionStatusCode = 'AwaitingPayout')
       OR NOT EXISTS (SELECT 1 FROM dbo.vDealDeliveryStageHistory WHERE collaborativeDealId = @DealId
                        AND isCurrent = 1 AND deliveryStageCode = 'Delivered' AND stageSequence = 5
                        AND changedByUserId = @Receiver)
       OR NOT EXISTS (SELECT 1 FROM dbo.vDealDeliveryCompletion WHERE collaborativeDealId = @DealId
                        AND isCompleted = 1 AND completionStatusCode = 'Completed'
                        AND completedAtUtc = deliveryRequesterConfirmedAtUtc
                        AND deliveryRequesterConfirmedByUserId = @Receiver)
       OR NOT EXISTS (SELECT 1 FROM dbo.CollaborativeDeal WHERE collaborativeDealId = @DealId
                        AND dealExecutionStatusCode = 'AwaitingPayout')
        THROW 51973, N'03: mutual confirmation did not complete the delivery.', 1;
    SELECT 'PASS' AS result, '03 Mutual confirmation: Delivered + AwaitingPayout' AS test;

    REVERT;
    SET @Impersonated = 0;

    ROLLBACK TRANSACTION;
    SELECT 'PASS' AS result, 'All 2026-11-28 smoke tests passed; changes rolled back' AS test;
END TRY
BEGIN CATCH
    IF @Impersonated = 1
        REVERT;

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;
END CATCH;
