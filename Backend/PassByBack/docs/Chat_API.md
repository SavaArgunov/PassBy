# Чат взаємодії — API

Повідомлення зберігає таблиця `UserMessage`; backend пише в неї лише процедурою `dbo.SendUserMessage` (вона ж перевіряє належність до чату, архівність і ліміт політики), читає таблицю напряму. Усі маршрути вимагають Bearer JWT; помилки мають вигляд `{ "code", "message" }`.

## Область видимості

| Стан | Хто бачить чат і може писати |
|---|---|
| `BeforeAgreement` — угоди ще не погоджено | кур'єр і замовник |
| `Agreed` — є погоджена угода | кур'єр, відправник і отримувач останньої погодженої угоди (замовник — завжди один із них); відправник/отримувач мають бути в стані `Active` і мати обліковий запис |

Склад визначається при кожному запиті, тому після погодження угоди доступ отримують відправник і отримувач, а чернетки без погодження склад не змінюють. Чат лишається доступним для читання й після завершення чи скасування угоди.

## Маршрути

| Метод | URL | Дія |
|---|---|---|
| GET | `/api/interactions/{id}/chat` | Склад, стан області видимості, право писати |
| POST | `/api/interactions/{id}/messages` | Надіслати повідомлення, 201 |
| GET | `/api/interactions/{id}/messages?page=1&pageSize=50&order=asc` | Історія з пагінацією |
| GET | `/api/interactions/{id}/messages/new?afterMessageId=0&waitSeconds=0` | Нові повідомлення без перезавантаження історії |

### GET /chat

```json
{
  "interactionContextId": 2, "interactionStatus": "Mutual", "scope": "Agreed", "agreedDealId": 50,
  "members": [ { "userId": 11, "roles": ["Deliverer"] }, { "userId": 12, "roles": ["DeliveryRequester", "Sender"] },
               { "userId": 13, "roles": ["Receiver"] } ],
  "myRoles": ["Receiver"],
  "canSend": true, "cannotSendReason": null,
  "messageCount": 5, "maxNumberMessages": null, "isArchived": false
}
```

`cannotSendReason`: `archived`, `limit_reached` (ліміт політики для `Unilateral` — 3 повідомлення на чат), `not_allowed`.

### POST /messages

Запит `{ "text": "Добрий день" }` (1–4000 символів після обрізання пробілів). Відповідь 201:

```json
{ "messageId": 8, "interactionContextId": 2, "authorUserId": 12, "authorRoles": ["DeliveryRequester", "Sender"],
  "text": "Добрий день", "sentAtUtc": "2026-12-21T12:00:00Z", "isMine": true }
```

Помилки: 400 `invalid_message`; 403 `not_chat_member`, `chat_send_not_allowed`; 404 `interaction_not_found`; 409 `chat_archived`, `chat_limit_reached`.

### GET /messages

`page` (1…1000000), `pageSize` (1…100, типово 50), `order` = `asc` (від найстарішого, типово) або `desc` (від найновішого). Хронологія — `sentAtUtc`, далі `messageId`. Відповідь: `items` (як вище), `page`, `pageSize`, `totalCount`, `hasMore`, `order`. Не учасник — 403 `not_chat_member`.

### GET /messages/new — отримання нових повідомлень

Клієнт один раз завантажує історію, запам'ятовує `messageId` останнього повідомлення і далі викликає:

`GET /api/interactions/2/messages/new?afterMessageId=7&waitSeconds=25`

* Повертає лише повідомлення з `messageId` більшим за `afterMessageId` (до 100 за раз) у хронологічному порядку.
* Якщо їх немає, запит чекає до `waitSeconds` (0…30, типово 0 — без очікування) і повертається одразу, щойно з'являється нове (long polling, перевірка раз на секунду). Після відповіді клієнт повторює запит з `lastMessageId`.
* Відповідь: `{ "items": [...], "lastMessageId": 9, "canSend": true }`; без новин `items` порожній, `lastMessageId` дорівнює `afterMessageId`.
* Доступ перевіряється на початку й перед відправленням відповіді.
