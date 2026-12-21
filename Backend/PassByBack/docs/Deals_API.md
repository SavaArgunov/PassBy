# Угоди PassBy — API Sprint 3–4

**Тимчасове обмеження для демонстрації.** Створення `PhoneParticipant` і методи запрошення повертають 503 `invitation_service_unavailable`. Telegram webhook не підключений. Доступні учасники `DeliveryRequester` і `TrustedConnection`. Раніше створених телефонних учасників автоматично не видалено і призначення їх ID через умови угоди окремо не заблоковане.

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
| POST | `/api/deals/{dealId}/participants/{participantId}/invitation` | Тимчасово недоступний, 503 для авторизованого замовника |
| GET | `/api/deals/{dealId}/participants/{participantId}/invitation` | Тимчасово недоступний, 503 для авторизованого замовника |
| GET | `/api/deals/{dealId}/confirmation` | Поточна редакція, погодження сторін |
| POST | `/api/deals/{dealId}/confirmation` | Погодити конкретну редакцію |
| GET | `/api/deals/{dealId}/participants` | Стан підтвердження участі відправника й отримувача |
| GET | `/api/deals/phone-participants/{phoneParticipantId}` | Стан телефонного запрошення (лише замовник, який його створив) |
| POST | `/api/deals/{dealId}/payment-method` | Вибрати свій платіжний метод (існуючий та активний) |
| GET | `/api/deals/{dealId}/confirmation-codes` | Код для QR учасника: відправник — код передачі, отримувач — код вручення |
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
- `PhoneParticipant` тимчасово недоступний, створення повертає 503 після валідації запиту.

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

### Підтвердження участі

`GET /api/deals/{dealId}/participants` (доступний кур'єру, замовнику й активним відправнику/отримувачу угоди):

```json
{
  "dealId": 5,
  "sender":   { "participantId": 10, "roleCode": "Sender", "sourceCode": "DeliveryRequester", "statusCode": "Active",
                "isConfirmed": true, "isDeliveryRequester": true, "userId": 44, "phoneParticipantId": null,
                "trustedConnectionId": null, "firstName": "Олена", "lastName": "Іваненко", "phoneNumber": null },
  "receiver": { "participantId": 11, "roleCode": "Receiver", "sourceCode": "PhoneParticipant", "statusCode": "Pending",
                "isConfirmed": false, "isDeliveryRequester": false, "userId": null, "phoneParticipantId": 9,
                "trustedConnectionId": null, "firstName": null, "lastName": null, "phoneNumber": "+380*******67" },
  "areAllConfirmed": false,
  "unconfirmedRoles": ["Receiver"]
}
```

`statusCode`: `Pending` — очікується підтвердження, `Active` — підтверджено, `Rejected` — відхилено. Повний номер телефону бачить лише замовник, іншим сторонам він маскується. `sender`/`receiver` — `null`, якщо учасника ще не призначено.

`GET /api/deals/phone-participants/{phoneParticipantId}` повертає `statusCode`, `isConfirmed`, номер, ім'я та час створення/підтвердження/скасування; чужий або відсутній запис — 404 `phone_participant_not_found`.

**Обмеження погодження.** `POST /confirmation` повертає 400 `participant_unavailable`, поки призначений відправник або отримувач не в стані `Active` (зокрема запрошений за телефоном і ще не підтвердив участь). Остаточну перевірку виконує також `AcceptCollaborativeDeal`.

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

### Видача кодів для QR

`GET /api/deals/{dealId}/confirmation-codes` (Bearer JWT) повертає код, який учасник показує для сканування курʼєром:

- відправник (`Sender`) отримує код передачі: `stage: "Handover"`, доступний в статусі `AwaitingHandover`;
- отримувач (`Receiver`) отримує код вручення: `stage: "Delivery"`, доступний в статусі `InTransit`.

Відповідь 200:

```json
{ "dealId": 5, "stage": "Handover", "code": "ABCD2345" }
```

Код отримується процедурою `dbo.GetDealDeliverySecretForParticipant` (скрипт `Database/PassBy_DeliverySecretIssuance_2026_12_19.sql`, скрипт 41) і розшифровується backend ключем `Deals:ConfirmationCodeKey`. Процедура перевіряє активного учасника, `Mutual`-взаємодію, актуальну угоду, успішну авторизацію оплати, відсутність несумісностей та невикористаний секрет. Код повертається при кожному GET, поки секрет не підтверджено; після підтвердження курʼєром повторний запит дає 409.

Помилки:
- 403 `codes_not_available_to_user` — користувач не є відправником або отримувачем угоди;
- 409 `codes_not_available` — неправильний статус угоди, секрет уже використано, або процедура не віддала секрет (зокрема, скрипт 41 ще не застосовано в БД);
- 404 `deal_not_found` — угоди не видно поточному користувачу.

Курʼєр код не отримує: він лише вводить код отримувача або відправника в `POST /stage` і `POST /completion`, а сам код йому не повертається.

**Відкрите питання.** Телефонні учасники без облікового запису код не отримують: для них потрібна перевірена телефонна сесія (OTP), якої в backend ще немає (SCRUM-263, SCRUM-264).
