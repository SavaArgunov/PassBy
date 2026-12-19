/*
    PassBy | Script 41
    Delivery secret issuance for participants

    Adds a dedicated read interface for authenticated
    delivery participants.

    Existing DeliverySecret permissions remain unchanged.

    Phone-only participants require a separate trusted
    authentication context and are outside this interface.
*/

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF @@TRANCOUNT <> 0
    THROW 59960, N'Ambient transaction is not allowed.', 1;

IF USER_NAME() <> N'dbo'
    THROW 59961, N'Database owner context is required.', 1;

IF DB_NAME() NOT IN (N'PassBy', N'PassBy_Sprint3-4')
    THROW 59962, N'Unexpected target database.', 1;

IF DATABASE_PRINCIPAL_ID(N'passby_backend') IS NULL
    THROW 59963, N'Backend principal does not exist.', 1;

IF OBJECT_ID(
    N'dbo.GetDealDeliverySecretForParticipant'
) IS NOT NULL
    THROW 59964, N'Target object already exists.', 1;

BEGIN TRY

    BEGIN TRANSACTION;

    EXEC sys.sp_executesql N'
    CREATE PROCEDURE dbo.GetDealDeliverySecretForParticipant

        @NegotiationId BIGINT,
        @ActorUserId BIGINT,
        @StageCode VARCHAR(16)

    AS
    BEGIN

        SET NOCOUNT ON;

        IF @NegotiationId IS NULL
           OR @ActorUserId IS NULL
           OR @StageCode IS NULL
           OR @StageCode NOT IN (''Handover'', ''Delivery'')

            THROW 59965, N''Invalid parameters.'', 1;

        SELECT
            d.negotiationId,
            s.deliverySecretId,
            s.confirmationTokenEncrypted

        FROM dbo.CollaborativeDeal AS d

        JOIN dbo.vCollaborativeDealDetails AS v
            ON v.negotiationId = d.negotiationId

        JOIN dbo.InteractionContext AS ic
            ON ic.interactionContextId =
                v.interactionContextId

        JOIN dbo.vDealParticipantDetails AS p
            ON p.negotiationId = d.negotiationId

            AND p.participantId =
                CASE @StageCode
                    WHEN ''Handover''
                        THEN d.senderParticipantId
                    WHEN ''Delivery''
                        THEN d.receiverParticipantId
                END

        JOIN dbo.UserAccount AS u
            ON u.userId = p.userId

        JOIN dbo.DeliverySecret AS s
            ON s.deliverySecretId =
                CASE @StageCode
                    WHEN ''Handover''
                        THEN d.startDeliverySecretId
                    WHEN ''Delivery''
                        THEN d.finishDeliverySecretId
                END

        WHERE d.negotiationId = @NegotiationId

          AND p.userId = @ActorUserId
          AND u.isBlocked = 0

          AND p.participantStatusCode = ''Active''

          AND ic.interactionStatusCode = ''Mutual''

          AND v.isAgreed = 1
          AND v.isActive = 1
          AND v.isLatestDeal = 1
          AND v.isExecutionBlocked = 0

          AND v.hasDealInconsistency = 0
          AND v.hasPaymentInconsistency = 0
          AND v.isPaymentOutcomeUncertain = 0

          AND v.isAuthorizationSucceeded = 1
          AND s.confirmedAtUtc IS NULL

          AND
          (
              (
                  @StageCode = ''Handover''
                  AND p.participantRoleCode = ''Sender''
                  AND v.dealExecutionStatusCode =
                      ''AwaitingHandover''
              )
              OR
              (
                  @StageCode = ''Delivery''
                  AND p.participantRoleCode = ''Receiver''
                  AND v.dealExecutionStatusCode =
                      ''InTransit''
              )
          );

        IF @@ROWCOUNT <> 1
            THROW 59966,
                N''Delivery secret is unavailable.'',
                1;

    END;
    ';

    GRANT EXECUTE
        ON OBJECT::dbo.GetDealDeliverySecretForParticipant
        TO passby_backend;

    IF OBJECT_ID(
        N'dbo.GetDealDeliverySecretForParticipant', N'P'
    ) IS NULL
        THROW 59967, N'Procedure creation failed.', 1;

    COMMIT TRANSACTION;

    SELECT
        N'Script 41' AS scriptName,
        DB_NAME() AS databaseName,
        N'GetDealDeliverySecretForParticipant' AS procedureName,
        N'PASS' AS result;

END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    THROW;

END CATCH;

SELECT
    negotiationId,
    participantId,
    participantRoleCode,
    participantSourceCode,
    participantStatusCode,
    userId
FROM dbo.vDealParticipantDetails
WHERE negotiationId = 118;