using Microsoft.Data.SqlClient;

namespace PassByBack.Services.Deals;

/// <summary>Помилка операції з угодою: HTTP-статус, машинний код і повідомлення.</summary>
public sealed record DealError(int Status, string Code, string Message);

public sealed class DealException(DealError error) : Exception(error.Message)
{
    public DealError Error { get; } = error;
}

public static class DealErrors
{
    // 400
    public static readonly DealError InvalidTerms =
        new(400, "invalid_terms", "Некоректні умови угоди.");
    public static readonly DealError TermsUnchanged =
        new(400, "terms_unchanged", "Нова редакція повинна змінювати хоча б одну умову угоди.");
    public static readonly DealError RequesterNotParty =
        new(400, "requester_not_party", "Замовник повинен бути відправником або отримувачем посилки.");
    public static readonly DealError DelivererIsParty =
        new(400, "deliverer_is_party", "Кур'єр не може бути відправником або отримувачем посилки.");
    public static readonly DealError InvalidStage =
        new(400, "invalid_stage", "Невідомий етап доставки. Допустимі: PickedUp, InProgress, Problem.");
    public static readonly DealError ProblemReasonRequired =
        new(400, "problem_reason_required", "Для етапу «Проблема» потрібно вказати причину; для інших етапів причина не вказується.");
    public static readonly DealError InvalidPickupCode =
        new(400, "invalid_pickup_code", "Неправильний код передачі посилки.");
    public static readonly DealError InvalidDeliveryCode =
        new(400, "invalid_delivery_code", "Неправильний код вручення посилки.");
    public static readonly DealError ParticipantUnavailable =
        new(400, "participant_unavailable", "Відправника або отримувача не знайдено, або його акаунт заблоковано.");

    // 403
    public static readonly DealError NotContractingParty =
        new(403, "not_contracting_party", "Цю дію може виконати лише кур'єр або замовник угоди.");
    public static readonly DealError DelivererOnly =
        new(403, "deliverer_only", "Цей етап може встановити лише кур'єр.");
    public static readonly DealError CompletionPartyOnly =
        new(403, "completion_party_only", "Завершення доставки підтверджують кур'єр і замовник або отримувач посилки.");
    public static readonly DealError CodesNotAvailableToUser =
        new(403, "codes_not_available_to_user", "Коди підтвердження доступні лише відправнику та отримувачу.");

    // 404
    public static readonly DealError DealNotFound =
        new(404, "deal_not_found", "Угоду не знайдено.");
    public static readonly DealError InteractionNotFound =
        new(404, "interaction_not_found", "Взаємодію не знайдено.");

    // 409
    public static readonly DealError InteractionNotMutual =
        new(409, "interaction_not_mutual", "Взаємодію ще не погоджено обома сторонами.");
    public static readonly DealError OrdersNotEligible =
        new(409, "orders_not_eligible", "Пов'язані замовлення не можуть брати участь в угоді.");
    public static readonly DealError ActiveDealExists =
        new(409, "active_deal_exists", "Для одного із замовлень уже існує активна угода.");
    public static readonly DealError OrderFulfilled =
        new(409, "order_fulfilled", "Одне із замовлень уже виконано.");
    public static readonly DealError DealNotDraft =
        new(409, "deal_not_draft", "Умови можна змінювати лише до підтвердження угоди обома сторонами.");
    public static readonly DealError TermsRevisionOutdated =
        new(409, "terms_revision_outdated", "Умови угоди змінилися. Оновіть угоду та повторіть дію.");
    public static readonly DealError DealFinalized =
        new(409, "deal_finalized", "Угоду завершено, її більше не можна змінювати.");
    public static readonly DealError InvalidTransition =
        new(409, "invalid_deal_transition", "Недопустимий перехід стану угоди.");
    public static readonly DealError AlreadyConfirmed =
        new(409, "already_confirmed", "Ви вже підтвердили цю редакцію умов. Очікується підтвердження іншої сторони.");
    public static readonly DealError CodesNotAvailable =
        new(409, "codes_not_available", "Коди підтвердження з'являються після погодження угоди і діють до її завершення.");
    public static readonly DealError StageSetByCompletion =
        new(409, "stage_set_by_completion", "Етап «Доставлена» встановлюється після підтвердження завершення обома сторонами.");
    public static readonly DealError DealNotInDelivery =
        new(409, "deal_not_in_delivery", "Угода не перебуває на етапі доставки.");
    public static readonly DealError InvalidStageTransition =
        new(409, "invalid_stage_transition", "Недопустимий перехід етапу доставки.");
    public static readonly DealError ProblemNotResolved =
        new(409, "problem_not_resolved", "Повідомлено про проблему з доставкою. Підтвердити завершення можна після її вирішення.");
    public static readonly DealError NotPickedUp =
        new(409, "not_picked_up", "Посилку ще не передано кур'єру.");
    public static readonly DealError Busy =
        new(409, "deal_busy", "Угода зараз змінюється іншим запитом. Повторіть спробу.");

    /// <summary>
    /// Перетворює помилку SQL Server на <see cref="DealError"/>.
    /// Повертає null для невідомих помилок: їх не слід приховувати.
    /// </summary>
    public static DealError? FromSql(SqlException ex) => ex.Number switch
    {
        // Параметри (Create/Update/Accept/Fail CollaborativeDeal)
        51110 or 51112 or 51422 or 51423 or 51442 or 51462 => InvalidTerms,
        51431 or 51487 => TermsUnchanged,

        // Угода або взаємодія відсутня; сторонній користувач бачить те саме,
        // щоб не розкривати існування чужих угод.
        51101 or 51114 => InteractionNotFound,
        51115 => InteractionNotFound,
        51424 or 51426 or 51427 or 51445 or 51447 or 51448 or 51463 or 51464 or 51465 => DealNotFound,

        // Стан взаємодії та замовлень
        51113 or 51425 or 51446 => InteractionNotMutual,
        51116 or 51117 or 51118 => OrdersNotEligible,
        51119 or 51454 => ActiveDealExists,
        51120 => OrderFulfilled,

        // Стан угоди
        51429 or 51450 or 51467 or 51488 or 51489 => DealNotDraft,
        51430 or 51453 => TermsRevisionOutdated,
        51452 => AlreadyConfirmed,
        51483 => DealFinalized,
        51485 => InvalidTransition,

        // Учасники (TR_CollaborativeDeal_Participants)
        51801 => RequesterNotParty,
        51802 => DelivererIsParty,
        51803 => ParticipantUnavailable,
        547 => ParticipantUnavailable,

        // Етапи доставки (ChangeDealDeliveryStage)
        51821 => InvalidStage,
        51822 => StageSetByCompletion,
        51823 => ProblemReasonRequired,
        51824 or 51825 => DealNotFound,
        51826 => DelivererOnly,
        51827 => DealNotInDelivery,
        51828 or 51830 => InvalidStageTransition,

        // Завершення доставки (ConfirmDealDeliveryCompletion)
        51841 => InvalidTerms,
        51842 or 51843 => DealNotFound,
        51844 => CompletionPartyOnly,
        51845 => DealNotInDelivery,
        51846 => ProblemNotResolved,
        51847 => NotPickedUp,
        51850 => InvalidTransition,

        // Конкурентні зміни
        51102 or 51103 or 51104 or 51428 or 51432 or 51433 or 51449 or 51451 or 51455 or 51456
            or 51466 or 51468 or 51469 or 51829 or 51848 or 2601 or 2627 or 1205 => Busy,

        _ => null
    };
}
