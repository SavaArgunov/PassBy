> **Архівний контракт (листопад 2026).** Для актуальної реалізації Sprint 3–4 див. [Deals API](../Backend/PassByBack/docs/Deals_API.md).

# Угоди та доставка (CollaborativeDeal)

Угода між **кур'єром** (автор `DelivererIntent`) і **замовником**
(автор `DeliveryRequesterIntent`) у межах погодженої (`Mutual`) взаємодії
`InteractionContext`. Окрім сторін угоди, в ній є **відправник** (передає
посилку кур'єру) і **отримувач** (приймає посилку). Замовник завжди є одним
із них, другим може бути третя особа.

Бізнес-правила зберігає й перевіряє БД (процедури, тригери, temporal-історія).
Бекенд лише викликає процедури та читає представлення. Прямий запис у таблиці
для `passby_backend` заборонено.

## Міграції

Запускати по черзі після `PassBy_Migration_2026-11-25.sql`, від імені dbo:

```bash
sqlcmd -S <server> -d PassBy -I -b -i Database/PassBy_Migration_2026-11-28_01_DealParticipants.sql
```

| Скрипт | Що додає |
|---|---|
| `..._01_DealParticipants.sql` | `TR_CollaborativeDeal_Participants`: замовник є відправником або отримувачем; кур'єр не є жодним із них; новий відправник/отримувач не заблокований |
| `..._02_DeliveryStages.sql` | `DeliveryStage`, журнал `DealDeliveryStageChange`, `vDealDeliveryStageHistory`, `ChangeDealDeliveryStage` |
| `..._03_DeliveryCompletion.sql` | `DealCompletionConfirmation`, `vDealDeliveryCompletion`, `ConfirmDealDeliveryCompletion` |

Перевірка після міграцій: `Tests/PassBy_SmokeTest_2026-11-28.sql` (усі зміни відкочуються).

## Модель угоди та погоджені умови

Зберігання: `dbo.CollaborativeDeal` (актуальна редакція) +
`dbo.CollaborativeDealHistory` (усі попередні редакції, system-versioned).
Читання: `dbo.vCollaborativeDealDetails`.

| Що зберігається | Де |
|---|---|
| Учасники | `senderUserId`, `receiverUserId`; сторони угоди беруться з пов'язаних Order |
| Пов'язані замовлення | `interactionContextId` → `delivererIntentId`, `deliveryRequesterIntentId` |
| Умови | точка отримання, точка доставки, `finalPriceWithoutCommission`, відправник, отримувач |
| Редакція умов | `termsRevision` = кількість Draft-версій в історії + 1 |
| Хто запропонував | `lastProposedByUserId` |
| Статус | `dealExecutionStatusCode` |

Правила (реалізовані в процедурах і тригерах БД):

1. Угоду може створити лише сторона `Mutual`-взаємодії. Створюється `Draft`,
   який резервує обидва Order (друга активна угода на них заборонена).
2. Автор пропозиції автоматично з нею погоджується.
3. До погодження будь-яка сторона може запропонувати нову редакцію
   (`PUT /terms`) з `expectedTermsRevision`. Неактуальна редакція → 409,
   редакція без змін → 400. Нова редакція скидає погодження іншої сторони.
4. Чернетку можна скасувати (`Draft → Failed`), після чого Order звільняються.
5. Після погодження обома сторонами умови, учасники, час погодження й секрети
   незмінні (`TR_CollaborativeDeal_ImmutableFinalStates`). `Fulfilled` і `Failed`
   незмінні повністю, угоди не видаляються.

## API

Усі маршрути вимагають JWT. Помилки мають формат `{ "code": "...", "message": "..." }`.
Для користувача, який не бере участі в угоді, вона не існує (404).
Відправник чи отримувач, що є третьою особою, бачить угоду, але не керує нею (403).

| Метод | Маршрут | Хто | Опис |
|---|---|---|---|
| GET | `/api/deals?active=true\|false` | будь-хто | Мої угоди |
| GET | `/api/deals/{id}` | учасник | Угода |
| POST | `/api/deals` | сторона взаємодії | Запропонувати умови (Draft) |
| PUT | `/api/deals/{id}/terms` | сторона угоди | Нова редакція умов |
| POST | `/api/deals/{id}/cancel` | сторона угоди | Скасувати чернетку |
| GET | `/api/deals/{id}/confirmation` | учасник | Стан взаємного підтвердження |
| POST | `/api/deals/{id}/confirmation` | сторона угоди | Підтвердити поточну редакцію |
| GET | `/api/deals/{id}/confirmation-codes` | відправник / отримувач | Коди передачі та отримання |
| GET | `/api/deals/{id}/stage` | учасник | Поточний етап доставки |
| GET | `/api/deals/{id}/stage/history` | учасник | Історія змін етапів |
| POST | `/api/deals/{id}/stage` | учасник (див. правила) | Змінити етап |
| GET | `/api/deals/{id}/completion` | учасник | Стан завершення доставки |
| POST | `/api/deals/{id}/completion` | кур'єр, замовник або отримувач | Підтвердити вручення |

```json
POST /api/deals
{
  "interactionContextId": 12,
  "receivingLatitude": 49.99, "receivingLongitude": 36.23,
  "destinationLatitude": 50.45, "destinationLongitude": 30.52,
  "finalPriceWithoutCommission": 300,
  "senderUserId": null, "receiverUserId": 41
}
```

`senderUserId` / `receiverUserId` необов'язкові: за замовчуванням ним стає замовник.

## Взаємне підтвердження угоди

Окремої таблиці підтверджень немає, обидва факти випливають з наявних даних:

* автор редакції (`lastProposedByUserId`) погоджується з нею, коли її пропонує;
  час його підтвердження — початок цієї Draft-версії в temporal-історії;
* друга сторона підтверджує `POST /confirmation` → `AcceptCollaborativeDeal`
  (`Draft → AwaitingHandover`), час її підтвердження — `agreedAtUtc`.

Угода погоджена лише тоді, коли поточну редакцію погодили обидві сторони.
Нова редакція (`PUT /terms`) скидає погодження іншої сторони.

```json
POST /api/deals/7/confirmation
{ "expectedTermsRevision": 2 }

200 OK
{
  "dealId": 7, "confirmationStatus": "Agreed", "dealStatus": "AwaitingHandover",
  "termsRevision": 2, "isAgreed": true, "agreedAtUtc": "2026-11-28T18:10:04Z",
  "deliverer":         { "userId": 3, "confirmed": true, "confirmedAtUtc": "2026-11-28T18:09:51Z" },
  "deliveryRequester": { "userId": 5, "confirmed": true, "confirmedAtUtc": "2026-11-28T18:10:04Z" },
  "awaitingUserId": null, "alreadyConfirmed": false
}
```

`confirmationStatus`: `AwaitingDeliverer`, `AwaitingDeliveryRequester`, `Agreed`, `Cancelled`.

| Ситуація | Відповідь |
|---|---|
| Повторне підтвердження (автор редакції або вже погоджена угода) | 200, `alreadyConfirmed: true`, нічого не змінюється |
| Редакція змінилася (`expectedTermsRevision` неактуальна) | 409 `terms_revision_outdated` |
| Скасована угода | 409 `deal_finalized` |
| Відправник/отримувач — третя особа | 403 `not_contracting_party` |
| Сторонній користувач | 404 `deal_not_found` |

### Коди підтвердження

У момент погодження бекенд генерує два 8-символьні коди й передає їх
`AcceptCollaborativeDeal` у зашифрованому вигляді (AES-256-GCM, ключ
`Deals:ConfirmationCodeKey`, base64 32 байти). Відправник бачить код передачі
(поки посилку не передано), отримувач бачить код доставки. Кур'єр кодів не
отримує: він вводить код, який йому показують при передачі та врученні посилки.

Ключ обов'язковий, без нього API не стартує. Для продакшену задайте власний
ключ (`openssl rand -base64 32`); зміна ключа робить коди наявних угод
нечитабельними.

## Етапи доставки та історія змін

Етап посилки погодженої угоди: `PickedUp` (Забрана), `InProgress` (У процесі),
`Delivered` (Доставлена), `Problem` (Проблема). Геолокація кур'єра не зберігається.

Зберігання: append-only журнал `dbo.DealDeliveryStageChange` (етап, порядковий
номер, час UTC, виконавець, причина проблеми). **Поточний етап** — останній
запис журналу, окремого поля немає. `vDealDeliveryStageHistory` додає
попередній етап і ознаку `isCurrent`. Змінити чи видалити запис неможливо
(тригер і права), новий запис додає лише `ChangeDealDeliveryStage`.

| Перехід | Хто | Стан угоди |
|---|---|---|
| — → `PickedUp` | кур'єр, з кодом передачі від відправника | `AwaitingHandover → InTransit` |
| `PickedUp` → `InProgress` | кур'єр | `InTransit` |
| `PickedUp` / `InProgress` → `Problem` | будь-який учасник, причина обов'язкова | `InTransit` |
| `Problem` → `InProgress` | кур'єр (проблему вирішено) | `InTransit` |
| → `Delivered` | лише взаємне підтвердження завершення | — |

`ConfirmDealHandover` для backend заборонено: передача посилки завжди має запис
`PickedUp` у журналі. Угоди, передані до міграції, отримують відновлений запис
`PickedUp` від імені кур'єра.

### API етапів

```json
POST /api/deals/7/stage
{ "stage": "PickedUp", "pickupCode": "K7QX-M2PA" }

POST /api/deals/7/stage
{ "stage": "Problem", "problemReason": "Посилка пошкоджена" }

200 OK
{ "changeId": 12, "sequence": 3, "previousStage": "InProgress", "stage": "Problem",
  "changedAtUtc": "2026-11-28T18:30:00Z", "changedByUserId": 41,
  "problemReason": "Посилка пошкоджена" }
```

`GET /stage` повертає `{ dealId, dealStatus, currentStage, lastChange }`.
`currentStage: null` означає, що посилку ще не передано кур'єру.
`GET /stage/history` повертає `{ dealId, changes: [...] }` у порядку переходів.
Код передачі нечутливий до регістру, пробілів і дефісів.

| Ситуація | Відповідь |
|---|---|
| Сторонній користувач | 404 `deal_not_found` |
| Не кур'єр встановлює `PickedUp` / `InProgress` | 403 `deliverer_only` |
| Неправильний чи відсутній код передачі | 400 `invalid_pickup_code` |
| `Problem` без причини або причина для іншого етапу | 400 `problem_reason_required` |
| Невідомий етап | 400 `invalid_stage` |
| `Delivered` вручну | 409 `stage_set_by_completion` |
| Недопустимий перехід (повтор, `Problem` до передачі тощо) | 409 `invalid_stage_transition` |
| Угода не погоджена або вже завершена | 409 `deal_not_in_delivery` |

## Результат завершення доставки

Підтвердження сторін зберігає `dbo.DealCompletionConfirmation`:
`(collaborativeDealId, partyCode)`, хто підтвердив, час отримання підтвердження.
Первинний ключ виключає повторне підтвердження тієї ж сторони, записи незмінні.

| Сторона (`partyCode`) | Хто може підтвердити |
|---|---|
| `Deliverer` | кур'єр, з кодом вручення від отримувача |
| `DeliveryRequester` | замовник або отримувач (якщо це третя особа) |

Підсумковий результат не дублюється окремою таблицею. Друге підтвердження
атомарно додає фінальний етап `Delivered` (час завершення та останній
підтверджувач) і переводить угоду `InTransit → AwaitingPayout`. Виплата
винагороди (`AwaitingPayout → Fulfilled`) — окремий процес, поза межами цих змін.
`vDealDeliveryCompletion` поєднує обидва підтвердження та час завершення.

Правила:

1. Підтверджувати можна, поки угода `InTransit`, а поточний етап `PickedUp` або `InProgress`.
2. Під час `Problem` підтвердження заборонено, спершу кур'єр вирішує проблему.
3. Повтор тієї ж сторони або підтвердження вже завершеної доставки нічого не змінює.
4. Підтвердження однієї сторони не завершує доставку.

`ConfirmDealDelivery` для backend заборонено. Угоди, доставлені до міграції,
отримують відновлений етап `Delivered` без підтверджень сторін (вони невідомі).

### API завершення доставки

```json
POST /api/deals/7/completion
{ "deliveryCode": "R4TN-8WQE" }        // лише кур'єр; замовник/отримувач надсилає {}

200 OK
{
  "dealId": 7, "completionStatus": "AwaitingDeliveryRequester", "dealStatus": "InTransit",
  "isCompleted": false, "completedAtUtc": null,
  "deliverer":         { "confirmed": true,  "confirmedByUserId": 3, "confirmedAtUtc": "2026-11-28T19:02:11Z" },
  "deliveryRequester": { "confirmed": false, "confirmedByUserId": null, "confirmedAtUtc": null },
  "awaitingParty": "DeliveryRequester", "myParty": "Deliverer", "wasRecorded": true
}
```

`completionStatus`: `NotConfirmed`, `AwaitingDeliverer`, `AwaitingDeliveryRequester`
(підтвердила лише одна сторона, `awaitingParty` вказує, чиє підтвердження ще потрібне),
`Completed` (обидві сторони підтвердили, етап `Delivered`, угода `AwaitingPayout`).

| Ситуація | Відповідь |
|---|---|
| Повторне підтвердження або доставку вже завершено | 200, `wasRecorded: false` |
| Кур'єр без коду вручення або з неправильним кодом | 400 `invalid_delivery_code` |
| Відправник, що є третьою особою | 403 `completion_party_only` |
| Сторонній користувач | 404 `deal_not_found` |
| Посилку ще не забрали | 409 `not_picked_up` / `deal_not_in_delivery` |
| Активна проблема | 409 `problem_not_resolved` |
| Паралельна зміна тієї ж угоди | 409 `deal_busy` (повторіть запит) |

## Обмеження та подальші кроки

* Виплата винагороди (`AwaitingPayout → Fulfilled`, `CompleteCollaborativeDeal`) не реалізована.
* Кількість спроб введення коду не обмежена: 8 символів з 31-символьного алфавіту
  (~8·10¹¹ варіантів), але rate limiting варто додати разом з іншими захистами API.
* Скасувати вже погоджену угоду неможливо: `TR_CollaborativeDeal_ImmutableFinalStates`
  дозволяє `Failed` лише з `Draft`. Це правило наявної схеми.
* API для замовлень замовника та взаємодій (`InteractionContext`) ще немає. Взаємодію
  до стану `Mutual` поки доводять процедури БД напряму.
* Локальна БД з Docker працює без `READ_COMMITTED_SNAPSHOT` (в Azure SQL він
  увімкнений за замовчуванням), тому під навантаженням можливі deadlock'и.
  Читання після них повторюються, а процедури повертають 409 `deal_busy`.
