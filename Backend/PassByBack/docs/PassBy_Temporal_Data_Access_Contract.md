# PassBy — Temporal Data Access Contract

> **Оновлення 15.12.2026 (Sprint 3–4).** Правила щодо фізичної таблиці `CollaborativeDeal`, її temporal-історії, редакцій і життєвого циклу нижче відповідають листопадовому знімку. Актуальна модель використовує `DealNegotiation`, `DealRevision`, `DealRevisionChange` та non-temporal `CollaborativeDeal`. Ставка комісії погодженої угоди обчислюється в `vDealPaymentState` на момент початку взаємодії. Див. [актуальний контракт API угод](Deals_API.md) та аудит від 15.12.2026. Принципи temporal-читання Order, посилок і політик залишаються застосовними.

**Версія:** 2026-11-24 · Azure SQL Database · `dbo` · `sas-dev`, коміт `3a22ee9`  
**Аудиторія:** розробники бекенду та ШІ-агенти команди.  
**Статус:** робочий контракт читання. Описує фактичну SQL-реалізацію за аудитом від 24.11.2026 та правила її використання, сформульовані для команди. Не є завданням на зміну БД. Часовий орієнтир для Order, посилки та комісії відповідає обговореній моделі; формальне командне затвердження окремо не перевірялося.

## 1. Основний принцип

**Обирай часовий зріз за призначенням даних, а не за типом таблиці.** У межах однієї відповіді API можуть одночасно бути актуальні дані, історичні умови взаємодії та погоджені умови угоди. Не застосовуй один глобальний `AS OF` до всього об'єктного графа.

Позначення:

- `t0 = InteractionContext.interactionStartAtUtc` — початок конкретної взаємодії.
- `agreedAtUtc` — факт та час остаточного погодження угоди; `NULL` означає, що погодження ще не було.
- CURRENT — читання основної таблиці без `FOR SYSTEM_TIME`.
- AS OF — відтворення версії, чинної на заданий момент системного часу UTC.

| Дані | Часовий зріз |
|---|---|
| Пошук, управління власними Order та посилками | CURRENT |
| Початкові умови обох Order у конкретній взаємодії | AS OF `t0` |
| Характеристики посилки у конкретній взаємодії | AS OF того самого `t0` |
| Комісія для конкретної взаємодії та її угод | AS OF `t0` |
| Політика чату | AS OF `t0`, за CURRENT статусом взаємодії |
| Умови чернетки та погодженої угоди, етап виконання | CURRENT CollaborativeDeal |
| Історія переговорів / виконання | Історичні версії конкретної угоди |
| Доступність Order, статус взаємодії, кількість повідомлень | CURRENT |

## 2. Temporal Tables у PassBy

Усі шість пар мають `SYSTEM_VERSIONING = ON`, період `validFrom` / `validTo` (`datetime2`, UTC) та `INFINITE` retention за останнім аудитом.

| Current table | History table |
|---|---|
| `DelivererIntent` | `DelivererIntentHistory` |
| `DeliveryRequesterIntent` | `DeliveryRequesterIntentHistory` |
| `DeliveryRequesterShipment` | `DeliveryRequesterShipmentHistory` |
| `PricingPolicy` | `PricingPolicyHistory` |
| `ChatAccessPolicy` | `ChatAccessPolicyHistory` |
| `CollaborativeDeal` | `CollaborativeDealHistory` |

### 2.1. Обов'язкові технічні правила

- Чинність версії: `validFrom <= t AND t < validTo`. Не використовуй `BETWEEN` для ручного пошуку версії. Для актуальної версії верхня межа дорівнює максимальному `datetime2`.
- `FOR SYSTEM_TIME AS OF @t` повертає стан на момент `@t`; `FOR SYSTEM_TIME ALL` — поточні та історичні версії ненульової тривалості. Звичайний SELECT не включає історію.
- Системний час версії визначається початком транзакції, а не моментом операції або COMMIT. Це system time, а не точний бізнес-час події. Не використовуй `validFrom` як заміну `createdAtUtc`, `interactionStartAtUtc` чи `agreedAtUtc`.
- Кілька оновлень одного ключа в одній транзакції можуть створити версії з `validFrom = validTo`. `FOR SYSTEM_TIME` їх пропускає, навіть у режимі ALL. Для врахування таких попередніх версій читай History Table напряму. Якщо потрібна також поточна версія, додай її окремо через `UNION ALL` із явно узгодженим набором колонок.
- Однакові часові межі не задають однозначного порядку всіх змін. Не вигадуй порядок нульових версій, якщо відсутній незалежний ключ послідовності.
- Не змінюй системні period columns, не записуй напряму в History Table, не очищай історію та не вимикай system versioning. Для CollaborativeDeal історія є частиною обчислення `termsRevision`. А для `InteractionContext` Order-и та комісія, а саме їх TT мають пряме предметне значення.
- Уникай UPDATE без зміни даних: SQL Server може зберегти зайву версію навіть тоді, коли значення не змінюються (такі "копії версій сутності" можуть бути небезпечними через використання механізму TT у доменному сенсі. А видалення таких порушників є майже неможливим без прямого втручання у механізм TT). Зміни виконуй згідно з наявними процедурами та обмеженнями БД. Не об'єднуй незалежні користувацькі операції у довгу транзакцію. Конкурентне оновлення іноді потребує повтору всієї транзакції після перечитування даних; не повторюй сліпо застарілу редакцію умов.
- Temporal History не є повноцінним event log: не гарантує наявності автора, причини чи точного часу бізнес-події.

## 3. InteractionContext — точка прив'язки

`InteractionContext` не є temporal-таблицею. Читай її актуальний запис для отримання `interactionContextId`, `interactionStartAtUtc`, `delivererIntentId`, `deliveryRequesterIntentId`, `interactionStatusCode` та `requestInitiatorCode`.

Для читання первинних умов взаємодії використовуй її `interactionStartAtUtc`, а не час створення Order, час погодження угоди або поточний час. Для іншої взаємодії з тим самим Order часовий зріз може бути іншим. Статус InteractionContext залишається актуальним: його історія переходів не відновлюється через TT.

Тобто доменна суть `InteractionContext` у тому, що вона природно описується саме версіями Order-ів (у БД визначені як Intent-и: історичний залишок від старого бачення через RawIntent), актуальними на момент `interactionStartAtUtc`, а не їх актуальні стани зараз. Ми виконали таку логіку через те, що сутності таблиць `DeliveryRequesterIntent`, `DelivererIntent` та `DeliveryRequesterShipment` можуть змінюватися, але почали взаємодію вони у конкретному стані.. і співрозмовник буде розраховувати саме на цей історичний стан.

## 4. Order та посилка

### DelivererIntent

- CURRENT: пошук кур'єрів, власні Order, актуальні маршрут, обмеження місткості, винагорода, час відправлення, статус публікації та доступність. Для збагаченого актуального стану використовуй `dbo.vDelivererIntentDetails`.
- AS OF `t0`: первинні умови кур'єрського Order у конкретній взаємодії. Читай базову temporal-таблицю за `delivererIntentId`.
- Не використовуй історичний `orderStatusCode` для дозволу нової операції. Доступність перевіряється на актуальних даних і наявними процедурами.

### DeliveryRequesterIntent

- CURRENT: пошук, управління Order, актуальні координати та діапазон ціни. `dbo.vDeliveryRequesterIntentDetails` повертає також актуальну посилку й похідні показники.
- AS OF `t0`: первинні умови Order замовника. `deliveryRequesterShipmentId` потрібно брати саме з історичної версії Order, а не з поточної.

### DeliveryRequesterShipment

- CURRENT: перегляд і редагування власної посилки поза історичним контекстом.
- AS OF `t0`: назва, опис, вага та габарити посилки, яка була пов'язана з Order на початку взаємодії. Застосуй той самий часовий зріз, що й до Order.
- Не підставляй сучасну посилку до історичного Order. Навіть якщо Order незмінний, його посилка може мати нову версію.

Приклад читання первинних умов однієї взаємодії. `@InteractionContextId` — параметр бекенду; авторизація виконується окремо.

```sql
DECLARE @t0 datetime2(7), @dId bigint, @rId bigint;
SELECT @t0 = interactionStartAtUtc,
       @dId = delivererIntentId,
       @rId = deliveryRequesterIntentId
FROM dbo.InteractionContext
WHERE interactionContextId = @InteractionContextId;

-- Якщо контекст не знайдено, припинити обробку.
SELECT d.*
FROM dbo.DelivererIntent FOR SYSTEM_TIME AS OF @t0 AS d
WHERE d.delivererIntentId = @dId;

SELECT r.*, s.shipmentName, s.shipmentDescription,
       s.shipmentWeight, s.shipmentLength,
       s.shipmentDepth, s.shipmentHeight
FROM dbo.DeliveryRequesterIntent FOR SYSTEM_TIME AS OF @t0 AS r
LEFT JOIN dbo.DeliveryRequesterShipment FOR SYSTEM_TIME AS OF @t0 AS s
  ON s.deliveryRequesterShipmentId = r.deliveryRequesterShipmentId
WHERE r.deliveryRequesterIntentId = @rId;
```

Для API обирай необхідні колонки; `LEFT JOIN` тут дозволяє виявити відсутню історичну посилку, а не приховати проблему. `NULL`/відсутня версія не означає дозвіл використовувати сучасні умови.

## 5. PricingPolicy — історична комісія

`PricingPolicy.commissionRate` — частка від 0 до 1 (0.10 = 10%). Для інформації про поточні тарифи читай CURRENT. Для розрахунку комісії в межах взаємодії (ми про `InteractionContext`) використовуй ставку на її `t0`:

```sql
SELECT p.commissionRate
FROM dbo.PricingPolicy FOR SYSTEM_TIME AS OF @t0 AS p
WHERE p.pricingPolicyId = 1;
```

`CollaborativeDeal.finalPriceWithoutCommission` — погоджена ціна без комісії. Не підміняй її іншою ціною з Order і не використовуй актуальну ставку для старої взаємодії. За відсутності історичної ставки не вигадуй значення 0.10 або 0.00. Правила округлення та платіжного розрахунку визначаються окремо. Наявні представлення та процедури завершення угоди **не повертають і не гарантують розрахунку історичної комісії**; це відповідальність бекенду.

## 6. ChatAccessPolicy — історична політика для актуального статусу

**Вже реалізовано в `dbo.vInteractionContextDetails` і `dbo.SendUserMessage`.** Політика обирається за актуальним `interactionStatusCode` і часовим зрізом `t0` (не за часом останнього повідомлення або переходу статусу).

Еквівалент наявного JOIN:

```sql
LEFT JOIN dbo.ChatAccessPolicy FOR SYSTEM_TIME ALL AS p
  ON p.interactionStatusCode = ic.interactionStatusCode
 AND p.validFrom <= ic.interactionStartAtUtc
 AND ic.interactionStartAtUtc < p.validTo
```

Поточне представлення повертає `maxNumberMessages`, `policyStatusDescription`, `policyValidFrom`, `policyValidTo`, актуальний `messageCount`, `isArchived`, `canSendMessage`.

- `maxNumberMessages IS NULL` означає відсутність ліміту лише за наявності відповідної політики. Відсутня політика — інша ситуація: надсилання забороняється. Процедура відхиляє таку операцію.
- Лічильник повідомлень охоплює всю взаємодію, а не окремого автора чи період поточного статусу.
- `isArchived` залежить від актуальної Fulfilled-угоди в іншій взаємодії, що має спільний Order. Fulfilled у поточній взаємодії сам по собі її не архівує.
- `canSendMessage` не є перевіркою доступу конкретного користувача. Надсилання виконується через `SendUserMessage`; авторизація читання та перевірка особи виклику — відповідальність бекенду.
- Не замінюй історичну політику поточною та не дублюй логіку ліміту без необхідності.

## 7. CollaborativeDeal — редакції умов і життєвий цикл

### Актуальний стан

Для UI та бекенду використовуй `dbo.vCollaborativeDealDetails` без `FOR SYSTEM_TIME`. Воно повертає актуальні умови угоди, `termsRevision`, `lastProposedByUserId`, `agreedAtUtc`, `delivererAccepted`, `deliveryRequesterAccepted`, `isAgreed`, `isActive`, `isFinalized` і авторів обох Order. Зашифровані секрети у view відсутні.

- `Draft`: актуальна пропозиція; останній автор пропозиції вважається таким, що погодив цю редакцію.
- Погодження іншою стороною встановлює `agreedAtUtc`, секрети та статус `AwaitingHandover`. Після цього умови незмінні, змінюється стан виконання.
- `Draft → AwaitingHandover → InTransit → AwaitingPayout → Fulfilled`; також `Draft → Failed`. Після погодження перехід до Failed наразі не реалізований.
- Для показу погоджених умов достатньо актуального запису CollaborativeDeal: не відновлюй їх з історичних Order або за допомогою AS OF `agreedAtUtc`. Історичний контекст Order — окрема інформація.

### Номер редакції (неймовірно чутливий до "пустих" Update!)

Фактична формула у `vCollaborativeDealDetails`:

```sql
-- cd — поточний запис CollaborativeDeal
(SELECT COUNT_BIG(*) FROM dbo.CollaborativeDealHistory AS h
 WHERE h.collaborativeDealId = cd.collaborativeDealId
   AND h.dealExecutionStatusCode = 'Draft')
+ CASE WHEN cd.dealExecutionStatusCode = 'Draft' THEN 1 ELSE 0 END
```

Номер починається з 1, збільшується при фактичному редагуванні Draft і зберігається при погодженні, скасуванні та переходах виконання. `termsRevision` не є фізичною колонкою. Пряме читання History тут навмисне: нульові Draft-версії також мають бути враховані. Не замінюй цей підрахунок `FOR SYSTEM_TIME ALL`, не обчислюй його з кількості всіх версій і не веди незалежний лічильник у бекенді.

Для `UpdateCollaborativeDealDraft` та `AcceptCollaborativeDeal` передавай `@ExpectedTermsRevision` із відображеної користувачу редакції. Якщо редакція застаріла, перечитай стан і вимагай повторної дії щодо актуальних умов; не погоджуй їх автоматично.

### Історія переговорів та виконання

Для історії станів ненульової тривалості використовуй базову таблицю, не view:

```sql
SELECT collaborativeDealId, finalPriceWithoutCommission,
       receivingCoordinates, destinationCoordinates,
       senderUserId, receiverUserId, lastProposedByUserId,
       agreedAtUtc, dealExecutionStatusCode, validFrom, validTo
FROM dbo.CollaborativeDeal FOR SYSTEM_TIME ALL
WHERE collaborativeDealId = @CollaborativeDealId
ORDER BY validFrom, validTo;
```

Для повного набору збережених Draft-редакцій читай `CollaborativeDealHistory WHERE dealExecutionStatusCode = 'Draft'` за ID угоди та, якщо поточний стан Draft, додавай поточний запис. Для фізичної історії виконання аналогічно враховуй усі потрібні версії history та current. Не видавай рядки з однаковим періодом за однозначно впорядковані події. `lastProposedByUserId` визначає автора пропозиції, а не виконавця переходу стану. Не повертай секрети підтвердження в історичних DTO або логах.

## 8. Контракти наявних представлень

| View | Що забезпечує звичайний SELECT | Чого не гарантує |
|---|---|---|
| `vDelivererIntentDetails` | Актуальний Order, кількість взаємодій/угод, доступність та остання/активна угода | Початкові умови конкретної взаємодії |
| `vDeliveryRequesterIntentDetails` | Актуальний Order і актуальна посилка; аналогічні агрегати | Історичні Order і посилка на `t0` |
| `vInteractionContextDetails` | Актуальні статус, повідомлення та архівність; історична політика чату | Історичні Order, посилка, комісія та повна авторизація користувача |
| `vCollaborativeDealDetails` | Актуальна угода, похідна редакція, погодження та стан | Повна хронологія, історичні умови Order, комісія |

SQL Server підтримує AS OF на сумісних views, але поширює зріз на temporal-джерела, а нетемпоральні джерела залишаються актуальними. Пряме читання History також не стає автоматично історично обмеженим. Через агрегати, змішані часові джерела та явний `FOR SYSTEM_TIME ALL` у `vInteractionContextDetails` **не застосовуй глобальний AS OF до цих чотирьох views як універсальний спосіб відтворення взаємодії**. Використовуй явні temporal-запити до базових таблиць. Поведінку конкретних комбінацій із view окремо не тестували.

## 9. Перевірки для бекенду та ШІ-агента

Перед реалізацією читання визнач: (1) контекст і право доступу; (2) часовий зріз кожної сутності; (3) зв'язки з версії відповідного часу; (4) потрібні актуальні похідні показники. Параметризуй запити та використовуй UTC без втрати точності `datetime2(7)`.

Якщо потрібної історичної версії немає, трактуй це як відсутність історичних даних або проблему цілісності. Не підставляй актуальні дані мовчки. Не припускай, що історія існує до ввімкнення system versioning або що system time тотожний фактичному часу спостереження користувачем. За потреби узгодженого багатозапитного читання використовуй відповідний транзакційний рівень ізоляції (snapshot isolation доступний за аудитом); це не замінює AS OF.

Не змінюй схему, views, процедури чи retention для обходу цих правил. 17 позитивних smoke-перевірок життєвого циклу пройшли на Azure SQL; окремі конкурентні, негативні та історичні сценарії не покрито повністю. Приклади SELECT у цьому документі пояснюють контракт, а не є новим протестованим SQL-модулем.

## 10. Джерела

- PassBy: повний аудит БД 24.11.2026 (`Повний аудит.txt`), секції temporal metadata (рядки 169–190), SQL module definitions (`SendUserMessage`, чотири views: рядки 778–808), extended properties та відомі обмеження.
- [Коміт 3a22ee9](https://github.com/SavaArgunov/PassBy/commit/3a22ee9) — `Database/PassBy_Migration_2026-11-24.sql`, `PassBy_SmokeTest_2026-11-24.sql`, `PassBy_Audit_Query.sql`. Об'єднана міграція не була перевірена повторним розгортанням.
- Microsoft Learn: [Temporal tables](https://learn.microsoft.com/en-us/sql/relational-databases/tables/temporal-tables), [Query data in a system-versioned temporal table](https://learn.microsoft.com/en-us/sql/relational-databases/tables/querying-data-in-a-system-versioned-temporal-table), [Considerations and limitations](https://learn.microsoft.com/en-us/sql/relational-databases/tables/temporal-table-considerations-and-limitations).
