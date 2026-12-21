using Microsoft.Data.SqlClient;

namespace PassByBack.Services.Deals;

public sealed record DealError(int Status, string Code, string Message);

public sealed class DealException(DealError error) : Exception(error.Message)
{
    public DealError Error { get; } = error;
}

public static class DealErrors
{
    public static readonly DealError InvalidTerms = new(400, "invalid_terms", "Некоректні умови угоди.");
    public static readonly DealError RevisionRequired = new(400, "revision_required", "Вкажіть ідентифікатор редакції умов угоди.");
    public static readonly DealError TermsUnchanged = new(400, "terms_unchanged", "Нова редакція повинна змінювати хоча б одну умову угоди.");
    public static readonly DealError RequesterNotParty = new(400, "requester_not_party", "Замовник повинен бути рівно одним з учасників доставки.");
    public static readonly DealError InvalidStage = new(400, "invalid_stage", "Для підтвердження передачі посилки вкажіть Handover.");
    public static readonly DealError InvalidPickupCode = new(400, "invalid_pickup_code", "Неправильний код передачі посилки.");
    public static readonly DealError InvalidDeliveryCode = new(400, "invalid_delivery_code", "Неправильний код вручення посилки.");
    public static readonly DealError ParticipantUnavailable = new(400, "participant_unavailable", "Учасник доставки недоступний або не відповідає умовам угоди.");
    public static readonly DealError InvalidPaymentMethod = new(400, "invalid_payment_method", "Платіжний метод недоступний або не належить користувачу.");
    public static readonly DealError NotContractingParty = new(403, "not_contracting_party", "Цю дію може виконати лише кур'єр або замовник угоди.");
    public static readonly DealError FieldNotEditable = new(403, "field_not_editable", "Ця сторона не може пропонувати зміни цього поля.");
    public static readonly DealError RequesterOnly = new(403, "requester_only", "Лише замовник може обирати учасників доставки.");
    public static readonly DealError DelivererOnly = new(403, "deliverer_only", "Підтвердження доставки виконує лише кур'єр.");
    public static readonly DealError AccountUnavailable = new(403, "account_unavailable", "Акаунт учасника недоступний.");
    public static readonly DealError CodesNotAvailableToUser = new(403, "codes_not_available_to_user", "Коди підтвердження призначені для відправника та отримувача.");
    public static readonly DealError PhoneParticipantNotFound = new(404, "phone_participant_not_found", "Телефонного учасника не знайдено.");
    public static readonly DealError DealNotFound = new(404, "deal_not_found", "Угоду не знайдено.");
    public static readonly DealError InteractionNotFound = new(404, "interaction_not_found", "Взаємодію не знайдено.");
    public static readonly DealError ParticipantNotConfirmed = new(409, "participant_not_confirmed", "Угоду не можна остаточно погодити, доки відправник і отримувач не підтвердили участь.");
    public static readonly DealError InteractionNotMutual = new(409, "interaction_not_mutual", "Взаємодію ще не погоджено обома сторонами.");
    public static readonly DealError OrdersNotEligible = new(409, "orders_not_eligible", "Пов'язані замовлення не можуть брати участь в угоді.");
    public static readonly DealError ActiveDealExists = new(409, "active_deal_exists", "Одне із замовлень зарезервоване або вже виконане.");
    public static readonly DealError DealNotDraft = new(409, "deal_not_draft", "Редагувати або погодити можна лише актуальну активну чернетку.");
    public static readonly DealError TermsRevisionOutdated = new(409, "terms_revision_outdated", "Умови угоди змінилися. Оновіть угоду та повторіть дію.");
    public static readonly DealError DealFinalized = new(409, "deal_finalized", "Угоду завершено, її більше не можна змінювати.");
    public static readonly DealError InvalidTransition = new(409, "invalid_deal_transition", "Поточний стан угоди не дозволяє виконати цю дію.");
    public static readonly DealError AlreadyConfirmed = new(409, "already_confirmed", "Ви вже підтвердили цю редакцію умов.");
    public static readonly DealError CodesNotAvailable = new(409, "codes_not_available", "Секрет підтвердження недоступний на поточному етапі.");
    public static readonly DealError IncompleteTerms = new(409, "incomplete_terms", "Не всі умови угоди погоджено або заповнено.");
    public static readonly DealError AuthorizationCancellationRequired = new(409, "authorization_cancellation_required", "Спочатку потрібно скасувати резервування коштів.");
    public static readonly DealError DealInconsistent = new(409, "deal_inconsistent", "Стан угоди або платежу не дозволяє продовжити виконання.");
    public static readonly DealError Busy = new(409, "deal_busy", "Угода зараз змінюється іншим запитом. Повторіть спробу.");

    public static DealError? FromSql(SqlException ex) => FromSqlNumber(ex.Number);

    // Номери THROW з процедур Sprint 3-4 та внутрішнього AcquireInteractionIntentLocks.
    public static DealError? FromSqlNumber(int number) => number switch
    {
        51101 or 52108 or 52109 => InteractionNotFound,
        51102 or 51103 or 51104 or 52513 or 2601 or 2627 or 1205 => Busy,
        52103 or 52104 or 52105 or 52106 or 52111 or 52113 or 52114 or 52115 or 52116 or 52117 or 52124 => InvalidTerms,
        52107 or 51446 or 52307 or 52405 or 52505 or 52905 => InteractionNotMutual,
        52110 or 52203 => OrdersNotEligible,
        52112 => FieldNotEditable,
        52118 or 52126 or 52127 or 52211 or 52313 or 52512 or 52514 => DealInconsistent,
        52119 or 51454 => ActiveDealExists,
        52120 or 52122 or 51453 => TermsRevisionOutdated,
        52121 or 51449 or 51450 => DealNotDraft,
        52123 => TermsUnchanged,
        52125 or 52209 or 52210 or 52823 or 52909 or 52910 => ParticipantUnavailable,
        51442 or 51443 or 51444 or 52206 or 52207 or 52208 or 52303 or 52305 or 52403 or 52503 or 52515
            or 52903 or 52904 or 52911 or 52912 => InvalidTerms,
        51445 or 51447 or 51448 or 52306 or 52309 or 52404 or 52504 or 52506 or 52507 => DealNotFound,
        51451 => DealInconsistent,
        51452 => AlreadyConfirmed,
        52204 or 52407 or 52508 or 52907 => AccountUnavailable,
        52205 => IncompleteTerms,
        52304 => CodesNotAvailable,
        52308 => DelivererOnly,
        52310 or 52311 or 52406 or 52509 or 52510 or 52516 or 52908 => InvalidTransition,
        52312 => CodesNotAvailable,
        59966 => CodesNotAvailable, // GetDealDeliverySecretForParticipant: секрет недоступний або вже використаний
        52408 => InvalidPaymentMethod,
        52511 => AuthorizationCancellationRequired,
        52906 => RequesterOnly,
        52919 => RequesterNotParty,
        _ => null
    };
}
