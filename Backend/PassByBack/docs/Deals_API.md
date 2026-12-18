# Угоди PassBy — API Sprint 3–4

Контракт звірено зі знімком `PassBy_Audit_2026-12-15_21-39-10.json` від 15.12.2026. Читання актуальної Azure SQL під `passby_backend` було недоступне (timeout). Документ `../../../Docs/Deals.md` описує попередню модель листопада.

## Модель та доступ

`dealId` у маршрутах і відповідях дорівнює `DealNegotiation.negotiationId` (SQL BIGINT/C# long). Переговори виникають при першій пропозиції в Mutual-взаємодії. `CollaborativeDeal` містить лише незмінні погоджені умови. `vCollaborativeDealDetails` повертає чернетки, погоджені угоди, стан оплати й доставки; статус визначається з фактів. NULL статусу означає, що штатний стан не вдалося класифікувати. Клієнт має враховувати `hasDealInconsistency`, `payment.hasPaymentInconsistency` та `isExecutionBlocked`.

- Кур'єр і замовник бачать угоду та можуть пропонувати умови, погоджувати або скасовувати її за правилами процедури. Активні зареєстровані учасники доставки бачать лише угоди, до яких належать.
- Відправник і отримувач мають `participantId`. Це інший тип ідентифікатора, ніж `userId`. Телефонний учасник може не мати `userId`. Рівно один учасник доставки у погодженій угоді — замовник, інший — довірена особа або підтверджений телефонний учасник.
- Поля чернетки (координати, ціна, учасники) можуть бути NULL. Ціна за наявності має бути додатною, decimal(18,2). Географічні точки передаються окремими latitude/longitude. Не вказані в пропозиції поля зберігають своє попереднє значення.
- `termsRevision` є порядковим номером редакції; `latestRevisionId` — реальний BIGINT ID поточної редакції. Історія умов у `DealRevision` та `DealRevisionChange`, реконструкція у `vDealRevisionDetails`. Temporal-історії CollaborativeDeal більше немає.
- Комісія у погодженій угоді читається з `vCollaborativeDealDetails` (включає `vDealPaymentState`, історична ставка на `interactionStartAtUtc`, округлення до 2 знаків). Якщо ставка відсутня, суми комісії залишаються NULL. Бекенд її не підміняє.

## Маршрути

Усі вимагають Bearer JWT. ID діючого користувача читається з перевіреного JWT.

| Метод | URL | Дія |
|---|---|---|
| GET | `/api/deals?active=true` | Мої угоди, `active` необов'язковий |
| GET | `/api/deals/{dealId}` | Поточні умови й стан |
| POST | `/api/deals` | Початкова пропозиція, 201 |
| PUT | `/api/deals/{dealId}/terms` | Нова редакція |
| POST | `/api/deals/{dealId}/cancel` | Скасування до передачі посилки, якщо фінансовий стан дозволяє |
| POST | `/api/deals/interactions/{interactionContextId}/participants` | Створити учасника доставки, 201, лише замовник |
| GET | `/api/deals/{dealId}/confirmation` | Поточна редакція, погодження сторін |
| POST | `/api/deals/{dealId}/confirmation` | Погодити конкретну редакцію |
| POST | `/api/deals/{dealId}/payment-method` | Вибрати свій платіжний метод (існуючий та активний) |
| GET | `/api/deals/{dealId}/confirmation-codes` | Видача секретів поки недоступна, див. нижче |
| GET | `/api/deals/{dealId}/stage` | Поточний факт фізичної доставки |
| GET | `/api/deals/{dealId}/stage/history` | Факти передачі та вручення |
| POST | `/api/deals/{dealId}/stage` | Кур'єр підтверджує передачу |
| GET | `/api/deals/{dealId}/completion` | Факт вручення отримувачу |
| POST | `/api/deals/{dealId}/completion` | Кур'єр підтверджує вручення |

## Формування угоди

Початкова пропозиція (обидві сторони можуть запропонувати координати й ціну):

```json
{
  "interactionContextId": 12,
  "receivingLatitude": 48.45,
  "receivingLongitude": 35.05,
  "destinationLatitude": 50.45,
  "destinationLongitude": 30.52,
  "finalPriceWithoutCommission": 250.00
}
```

Замовник створює учасників через `/api/deals/interactions/12/participants`. Джерела за контрактом БД:

- `{ "participantSourceCode": "DeliveryRequester" }`
- `{ "participantSourceCode": "TrustedConnection", "trustedConnectionId": 42 }`
- `{ "participantSourceCode": "PhoneParticipant", "phoneNumber": "<номер у форматі E.164>" }` (стан Pending; підтвердження номера потребує окремого OTP-механізму, якого в цьому backend ще немає).

Відповідь містить `participantId`, `participantSourceCode`, `participantStatusCode`, `requesterUserId`, `trustedConnectionId`, `phoneParticipantId`. Замовник використовує отримані ID у новій редакції. `senderUserId`/`receiverUserId` у запитах більше не підтримуються.

```json
{
  "expectedRevisionId": 85,
  "senderParticipantId": 10,
  "receiverParticipantId": 11
}
```

Обидві сторони не можуть бути одним учасником. Перевірку джерела, ролі пропонента, доступності та повноти виконує БД; обидва учасники повинні бути Active при остаточному погодженні.

З `GET /api/deals/{dealId}` зберігаємо `latestRevisionId`, відображаємо умови й після явного погодження надсилаємо:

```json
{ "expectedRevisionId": 85 }
```

У `PUT /terms` та `POST /confirmation` дозволено також старе поле `expectedTermsRevision` із поточним порядковим номером цієї угоди. Якщо обидва поля присутні, обидва мають відповідати поточній редакції. Після 409 `terms_revision_outdated` клієнт оновлює умови і просить користувача підтвердити їх повторно. Повторне погодження тієї самої редакції повертає `alreadyConfirmed: true`. Відсутність очікуваної редакції — 400 `revision_required`.

## Виконання та оплата

`Draft → AwaitingPaymentMethodSelection → AwaitingPaymentAuthorization → AwaitingHandover → InTransit → AwaitingPayout → Fulfilled`.

Погодження іншою стороною створює незмінний запис CollaborativeDeal і повертає `AwaitingPaymentMethodSelection`. Вибір платіжного методу: `{ "paymentMethodId": 42 }`. Це фіксує вибір у БД, не виконує платіж. Авторизація, списання, виплата та розблокування резерву потребують інтеграції платіжного провайдера. `CompleteCollaborativeDeal` лише перевіряє факт Fulfilled, його не встановлює.

Скасування можливе до Handover при дотриманні фінансових умов. Якщо резервування ще не скасовано, повертається 409 `authorization_cancellation_required`. Невизначений платіжний результат не є підставою для автоматичного повторення операції.

### Фізична доставка

Після успішної авторизації коштів кур'єр підтверджує передачу через `/stage`:

```json
{ "stage": "Handover", "pickupCode": "<код відправника>" }
```

При врученні кур'єр надсилає `/completion`:

```json
{ "deliveryCode": "<код отримувача>" }
```

Backend викликає `GetDealDeliverySecretForVerification`, порівнює код з розшифрованим значенням і передає той самий шифротекст у `ConfirmDealHandover` або `ConfirmDealDelivery`. Успішна передача дає InTransit, вручення — AwaitingPayout. Платіжний стан залишається окремим.

`GET /stage/history` містить максимум два факти (Handover і Delivery), із `sequence`, `previousStage`, `stage`, `changedAtUtc`, `changedByUserId`. Старі `changeId`, `problemReason`, `PickedUp`, `InProgress`, `Problem`, `Delivered` видалено відповідно до рішення Sprint 3–4. `GET /completion` і `POST /completion` повертають `dealId`, `dealStatus`, `isCompleted` (фізичне вручення), `completedAtUtc`, `confirmedByUserId`, `wasRecorded` (null для GET). Окремого підтвердження замовником немає. Повтор кур'єра після вже записаного факту повертає `wasRecorded: false` без запису.

### Видача секретів — відкрите рішення

Стара документація й код передбачали показ коду або QR відправнику й отримувачу. Мобільний README описує демонстраційний код вручення; фактичного виклику `/api/deals` у мобільному і вебклієнті на цій гілці немає. Sprint 3–4 підтверджує сценарій сканування QR, але не надає процедури видачі секретів.

Backend генерує дві різні випадкові комбінації при прийнятті редакції, шифрує AES-256-GCM (налаштування `Deals:ConfirmationCodeKey`) і передає у `AcceptCollaborativeDeal`. БД атомарно створює два записи DeliverySecret і посилання на них у погодженій угоді. При передачі/врученні БД встановлює час і виконавця відповідного підтвердження. Ключ потрібен для перевірки раніше створених кодів.

`passby_backend` має DENY SELECT на DeliverySecret. Єдина спеціалізована процедура отримання шифротексту `GetDealDeliverySecretForVerification` допускає активного кур'єра у відповідному стані, після авторизації. Вона не дозволяє відправнику чи отримувачу одержати свій код. Публічний GET `/confirmation-codes` для уповноважених зареєстрованих учасників зараз явно повертає 409 `code_issuance_unavailable`; секрети не розкриваються. Для інших користувачів діють 403/404. Потрібно узгодити один з варіантів:

1. Окрема процедура видачі потрібного шифротексту за активним учасником/етапом, з EXECUTE для backend. Backend перевіряє авторизацію, розшифровує і показує потрібний QR лише цільовому учаснику у спеціальному інтерфейсі. Для телефонних учасників потрібна перевірена телефонна сесія/OTP. Змінюються БД, backend і мобільний клієнт.
2. Цільова доставка коду після успішного погодження (наприклад, через підтверджений зовнішній канал). Потрібен сервіс відправлення та захищений механізм повторної доставки/відновлення після збою, зазвичай з вузько авторизованою процедурою читання або атомарним захищеним outbox. Поточна БД не надає повторної видачі. Зміни каналу/БД потребують узгодження.

До визначення механізму повний сценарій доставки з новими угодами неможливо завершити лише через цей API.
