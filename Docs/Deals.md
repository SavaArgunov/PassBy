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
