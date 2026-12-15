# PassBy | Database Schema and Behavioral Documentation

Sprint 3–4 · 14 грудня 2026 · редакція після скрипту №39 і міграції Azure.

Цей довідник описує фактичну структуру, а не нові вимоги. Джерело фізичної моделі: `PassBy_Postflight_Azure_2026-12-14_17-17-21-556Z.json` і `_Details.json`. Семантичні описи сформовано за визначеннями SQL-модулів, історією проєктування та `PassBy_Database_Design_Rationale.md`. Параметри, типи, NULL, ключі, індекси та права отримано з Postflight; описи поведінки є статичним аналізом. SQL-скрипт документації окремий, виконання ще не підтверджено.

## Як використовувати

- `PassBy_Documentation_Sprint3-4.sql` додає/оновлює тільки `MS_Description`, з перевіркою цільових об'єктів та raw SHA256 модулів для Local/Azure, транзакцією й перевіркою точного вмісту. Спочатку запустити на локальному еталоні, після PASS на Azure. Повтор ідемпотентний. Не є додатковою бізнес-міграцією.
- Права в описах є ефективними правами `passby_backend` за Postflight: 1 = дозволено, 0 = не дозволено. Це не авторизація кінцевого користувача; backend повинен передавати автентифіковану ідентичність, обмежувати доступ до персональних даних і перевіряти зовнішні факти. Прямі права на колонку та права на рівні об'єкта слід розглядати разом.
- `vCollaborativeDealDetails` є read model життєвого циклу, а не команда зміни стану. Draft → AwaitingPaymentMethodSelection → AwaitingPaymentAuthorization → AwaitingHandover → InTransit → AwaitingPayout → Fulfilled; Failed до handover з належним фінансовим врегулюванням. Суперечливий/невизначений стан не дозволяє штатно продовжувати виконання. Не плутати negotiationId з історичним collaborativeDealId.
- Платіжний сценарій: GetNextDealPaymentOperation повертає параметри, backend здійснює зовнішній виклик, CreatePaymentOperationAttempt записує результат. Немає lease, повного reconciliation, гарантії exactly-once, адміністративних тупикових сценаріїв або обробки строку резерву. Відповіді WFP і фінансовий контракт потребують інтеграційного тестування.
- Збереження історії: 5 temporal-пар (INFINITE retention), окремо історія пропозицій, платежів, верифікації, довіри та підтверджень секрету. Відмінність Local/Azure у глобальному прапорці temporal retention не змінює поточні INFINITE-політики.
- Тестування: 1648 сценаріїв (1427 PASS, 30 FAIL, 57 ERROR, 134 SKIP, 0 BLOCK); тестовий пакет не охоплює окремо нову процедуру №39 та зовнішні інтеграції. Це не підтвердження безпомилковості. Postflight після міграції: 2398/2399 елементів відповідності; 67/67 нормалізованих модулів. Документ не описує адміністративну підсистему, яку не реалізовано.

## Покриття системних описів

| Категорія | Кількість |
|---|---:|
| Таблиці (включно з 5 history) | 50 |
| Представлення | 27 |
| Процедури | 34 |
| Тригери | 6 |
| Колонки таблиць | 272 |
| Колонки представлень | 441 |
| Параметри | 145 |
| PK/UQ | 57 |
| FK | 55 |
| CHECK | 44 |
| DEFAULT | 27 |
| Індекси | 85 |
| **Усього MS_Description** | **1243** |

Схема `dbo`; compatibility level 170, collation `Latin1_General_100_CI_AS_SC_UTF8`, RCSI/Snapshot isolation увімкнені. 63 довідникові записи описано нижче у відповідних таблицях; їх значення не змінюються скриптом.

## Таблиці


### `AllowedProposedRole`

Довідник ролей, уповноважених пропонувати зміни умов: Deliverer, DeliveryRequester, Both. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `proposerCode` | `varchar(64)` | ні | Роль, якій дозволено пропонувати зміни відповідного поля. Backend: SELECT=1, UPDATE=0. |
| `proposerDescription` | `nvarchar(500)` | ні | Текстове пояснення ролі пропонента. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_AllowedProposedRole` | Первинний ключ: proposerCode ASC. CLUSTERED. |
| `PK_AllowedProposedRole` | Індекс CLUSTERED UNIQUE: proposerCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Both | {"proposerCode": "Both", "proposerDescription": "Обидві сторони взаємодії"} |
| Deliverer | {"proposerCode": "Deliverer", "proposerDescription": "Кур’єр"} |
| DeliveryRequester | {"proposerCode": "DeliveryRequester", "proposerDescription": "Замовник"} |

### `AttemptStatus`

Довідник результатів звернення до платіжного провайдера. Succeeded є заявленим результатом, а не самостійним доказом семантичної успішності. CommunicationError і ProviderPending не дозволяють вважати платіж невиконаним. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `attemptStatusCode` | `varchar(64)` | ні | Код заявленого результату звернення до платіжного провайдера; не самостійна гарантія успішності. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_AttemptStatus` | Первинний ключ: attemptStatusCode ASC. CLUSTERED. |
| `PK_AttemptStatus` | Індекс CLUSTERED UNIQUE: attemptStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| CommunicationError | {"attemptStatusCode": "CommunicationError", "statusDescription": "Спроба завершилася помилкою зв’язку. Фактичний результат операції невідомий."} |
| ProviderPending | {"attemptStatusCode": "ProviderPending", "statusDescription": "Спроба завершена. Провайдер повідомив, що фінансова операція ще обробляється."} |
| ProviderRejected | {"attemptStatusCode": "ProviderRejected", "statusDescription": "Провайдер відхилив виконання фінансової операції."} |
| Succeeded | {"attemptStatusCode": "Succeeded", "statusDescription": "Провайдер підтвердив успішне виконання фінансової операції."} |

### `ChatAccessPolicyHistory`

Автоматична system-versioned історія ChatAccessPolicy. Зберігає попередні версії атрибутів та UTC-інтервали чинності. Для історичного зрізу використовувати FOR SYSTEM_TIME AS OF на основній таблиці; пряме читання історії показує також фізичні версії нульової тривалості. Не самостійна предметна сутність; прямий запис backend заборонено. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. Backend: SELECT=1, UPDATE=0. |
| `maxNumberMessages` | `int` | так | Загальний числовий ліміт повідомлень; NULL — без числового ліміту. Backend: SELECT=1, UPDATE=0. |
| `policyStatusDescription` | `nvarchar(500)` | ні | Пояснення політики чату для статусу взаємодії. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `ix_ChatAccessPolicyHistory` | Індекс CLUSTERED: validFrom, validTo. |

### `ChatAccessPolicy`

Темпоральна політика кількості повідомлень для InteractionStatus. NULL означає відсутність числового ліміту. Версія вибирається за часом створення взаємодії та її поточним статусом. Архівність і право конкретного автора перевіряються окремо. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0. Temporal: [dbo].[ChatAccessPolicyHistory]; retention INFINITE.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. FK: [dbo].[InteractionStatus].[interactionStatusCode]. Backend: SELECT=1, UPDATE=0. |
| `maxNumberMessages` | `int` | так | Загальний числовий ліміт повідомлень; NULL — без числового ліміту. Backend: SELECT=1, UPDATE=0. |
| `policyStatusDescription` | `nvarchar(500)` | ні | Пояснення політики чату для статусу взаємодії. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_ChatAccessPolicy` | Первинний ключ: interactionStatusCode ASC. CLUSTERED. |
| `FK_ChatAccessPolicy_InteractionStatus` | Зовнішній ключ: interactionStatusCode → interactionStatusCode у [dbo].[InteractionStatus]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_ChatAccessPolicy_MaxMessages` | Обмеження допустимих значень: ([maxNumberMessages] IS NULL OR [maxNumberMessages]>=(0)). |
| `PK_ChatAccessPolicy` | Індекс CLUSTERED UNIQUE: interactionStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Mutual | {"interactionStatusCode": "Mutual", "maxNumberMessages": null, "policyStatusDescription": "Розблокований чат: при двосторонній взаємодії чат не має обмежень."} |
| Rejected | {"interactionStatusCode": "Rejected", "maxNumberMessages": null, "policyStatusDescription": "Розблокований чат: при завершеній взаємодії чат не має обмежень."} |
| Unilateral | {"interactionStatusCode": "Unilateral", "maxNumberMessages": 3, "policyStatusDescription": "Обмежений чат: у обносторонній взаємодії чат обмежений."} |

### `CollaborativeDeal`

Типізований факт остаточного погодження умов, спільний PK/FK negotiationId з DealNegotiation. Чернетка не зберігається тут; статус виконання виводиться з переговорів, доставки та фінансів. Два обов'язкові учасники й два різні секрети; ціна без комісії, UAH, зовнішнє посилання. Створюється AcceptCollaborativeDeal; прямий DML backend обмежено. Не використовувати як змінювану чернетку. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. FK: [dbo].[DealNegotiation].[negotiationId]. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | ні | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | ні | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithoutCommission` | `decimal(18,2)` | ні | Остаточно погоджена додатна ціна без комісії, UAH; не змінювана чернетка. Backend: SELECT=1, UPDATE=0. |
| `currency` | `char(3)` | ні | Трилітерний код валюти; для погодженої угоди UAH. DEFAULT ('UAH'). Backend: SELECT=1, UPDATE=0. |
| `orderReference` | `nvarchar(100)` | ні | Зовнішнє посилання на замовлення/фінансову операцію; для погодженої угоди генерується GUID. Backend: SELECT=1, UPDATE=0. |
| `agreedAtUtc` | `datetime2(7)` | ні | UTC-момент остаточного погодження умов. Backend: SELECT=1, UPDATE=0. |
| `senderParticipantId` | `bigint` | ні | Ідентифікатор учасника в ролі відправника. FK: [dbo].[DealParticipant].[participantId]. Backend: SELECT=1, UPDATE=0. |
| `receiverParticipantId` | `bigint` | ні | Ідентифікатор учасника в ролі отримувача. FK: [dbo].[DealParticipant].[participantId]. Backend: SELECT=1, UPDATE=0. |
| `startDeliverySecretId` | `bigint` | ні | Ідентифікатор секрету передачі посилки кур'єру. FK: [dbo].[DeliverySecret].[deliverySecretId]. Backend: SELECT=1, UPDATE=0. |
| `finishDeliverySecretId` | `bigint` | ні | Ідентифікатор секрету підтвердження вручення. FK: [dbo].[DeliverySecret].[deliverySecretId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_CollaborativeDeal` | Первинний ключ: negotiationId ASC. CLUSTERED. |
| `UQ_CollaborativeDeal_FinishDeliverySecret` | Обмеження унікальності: finishDeliverySecretId ASC. NONCLUSTERED. |
| `UQ_CollaborativeDeal_OrderReference` | Обмеження унікальності: orderReference ASC. NONCLUSTERED. |
| `UQ_CollaborativeDeal_StartDeliverySecret` | Обмеження унікальності: startDeliverySecretId ASC. NONCLUSTERED. |
| `FK_CollaborativeDeal_DealNegotiation` | Зовнішній ключ: negotiationId → negotiationId у [dbo].[DealNegotiation]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_CollaborativeDeal_FinishDeliverySecret` | Зовнішній ключ: finishDeliverySecretId → deliverySecretId у [dbo].[DeliverySecret]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_CollaborativeDeal_ReceiverParticipant` | Зовнішній ключ: receiverParticipantId → participantId у [dbo].[DealParticipant]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_CollaborativeDeal_SenderParticipant` | Зовнішній ключ: senderParticipantId → participantId у [dbo].[DealParticipant]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_CollaborativeDeal_StartDeliverySecret` | Зовнішній ключ: startDeliverySecretId → deliverySecretId у [dbo].[DeliverySecret]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_CollaborativeDeal_Currency` | Обмеження допустимих значень: ([currency]='UAH'). |
| `CK_CollaborativeDeal_DestinationCoordinates` | Обмеження допустимих значень: ([destinationCoordinates].[STSrid]=(4326) AND [destinationCoordinates].[STGeometryType]()=N'Point' AND [destinationCoordinates].[STIsEmpty]()=(0)). |
| `CK_CollaborativeDeal_DifferentParticipants` | Обмеження допустимих значень: ([senderParticipantId]<>[receiverParticipantId]). |
| `CK_CollaborativeDeal_DifferentSecrets` | Обмеження допустимих значень: ([startDeliverySecretId]<>[finishDeliverySecretId]). |
| `CK_CollaborativeDeal_OrderReference` | Обмеження допустимих значень: (len(Trim([orderReference]))>(0)). |
| `CK_CollaborativeDeal_Price` | Обмеження допустимих значень: ([finalPriceWithoutCommission]>(0)). |
| `CK_CollaborativeDeal_ReceivingCoordinates` | Обмеження допустимих значень: ([receivingCoordinates].[STSrid]=(4326) AND [receivingCoordinates].[STGeometryType]()=N'Point' AND [receivingCoordinates].[STIsEmpty]()=(0)). |
| `PK_CollaborativeDeal` | Індекс CLUSTERED UNIQUE: negotiationId. |
| `UQ_CollaborativeDeal_FinishDeliverySecret` | Індекс NONCLUSTERED UNIQUE: finishDeliverySecretId. |
| `UQ_CollaborativeDeal_OrderReference` | Індекс NONCLUSTERED UNIQUE: orderReference. |
| `UQ_CollaborativeDeal_StartDeliverySecret` | Індекс NONCLUSTERED UNIQUE: startDeliverySecretId. |

### `ConnectionStatusCode`

Довідник похідних станів довіреного зв'язку: Pending, Rejected, Active, Terminated. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `connectionCode` | `varchar(64)` | ні | Код стану довіреного зв'язку. Backend: SELECT=1, UPDATE=0. |
| `connectionDescription` | `nvarchar(500)` | ні | Текстове пояснення стану зв'язку. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_ConnectionStatusCode` | Первинний ключ: connectionCode ASC. CLUSTERED. |
| `PK_ConnectionStatusCode` | Індекс CLUSTERED UNIQUE: connectionCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Active | {"connectionCode": "Active", "connectionDescription": "Активний довірений зв’язок"} |
| Pending | {"connectionCode": "Pending", "connectionDescription": "Очікує підтвердження"} |
| Rejected | {"connectionCode": "Rejected", "connectionDescription": "Запит відхилено"} |
| Terminated | {"connectionCode": "Terminated", "connectionDescription": "Довірений зв’язок припинено"} |

### `DealEditableFields`

Каталог п'яти дозволених полів переговорів: метадані фізичних колонок CollaborativeDeal та роль пропонента. Не універсальний EAV-конструктор. Ідентифікатори системного каталогу залежать від екземпляра БД; після міграції потрібне коректне зв'язування. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `fieldCode` | `varchar(64)` | ні | Семантичний код одного з дозволених полів умов. Backend: SELECT=1, UPDATE=0. |
| `deal_object_id` | `int` | ні | Системний object_id CollaborativeDeal; залежить від екземпляра. Backend: SELECT=1, UPDATE=0. |
| `deal_column_id` | `int` | ні | Системний column_id цільової колонки; локальний для об'єкта. Backend: SELECT=1, UPDATE=0. |
| `deal_field_name` | `sysname` | ні | Фізична назва колонки погодженої угоди. Backend: SELECT=1, UPDATE=0. |
| `deal_field_type_id` | `int` | ні | Системний type ID цільової колонки; перевіряється зі схемою. Backend: SELECT=1, UPDATE=0. |
| `proposerCode` | `varchar(64)` | ні | Роль, якій дозволено пропонувати зміни відповідного поля. FK: [dbo].[AllowedProposedRole].[proposerCode]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealEditableFields` | Первинний ключ: fieldCode ASC. CLUSTERED. |
| `UQ_DealEditableFields_TargetColumn` | Обмеження унікальності: deal_object_id ASC, deal_column_id ASC. NONCLUSTERED. |
| `FK_DealEditableFields_AllowedProposedRole` | Зовнішній ключ: proposerCode → proposerCode у [dbo].[AllowedProposedRole]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DealEditableFields_ColumnId` | Обмеження допустимих значень: ([deal_column_id]>(0)). |
| `CK_DealEditableFields_TypeId` | Обмеження допустимих значень: ([deal_field_type_id]>(0)). |
| `PK_DealEditableFields` | Індекс CLUSTERED UNIQUE: fieldCode. |
| `UQ_DealEditableFields_TargetColumn` | Індекс NONCLUSTERED UNIQUE: deal_object_id, deal_column_id. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| PriceWithoutCommission | {"fieldCode": "PriceWithoutCommission", "proposerCode": "Both", "deal_field_name": "finalPriceWithoutCommission", "actualObject": "[dbo].[CollaborativeDeal]", "actualColumn": "finalPriceWithoutCommission", "storedType": "[sys].[decimal]", "actualType": "[sys].[decimal]", "validBinding": true} |
| Receiver | {"fieldCode": "Receiver", "proposerCode": "DeliveryRequester", "deal_field_name": "receiverParticipantId", "actualObject": "[dbo].[CollaborativeDeal]", "actualColumn": "receiverParticipantId", "storedType": "[sys].[bigint]", "actualType": "[sys].[bigint]", "validBinding": true} |
| Sender | {"fieldCode": "Sender", "proposerCode": "DeliveryRequester", "deal_field_name": "senderParticipantId", "actualObject": "[dbo].[CollaborativeDeal]", "actualColumn": "senderParticipantId", "storedType": "[sys].[bigint]", "actualType": "[sys].[bigint]", "validBinding": true} |
| destinationCoordinates | {"fieldCode": "destinationCoordinates", "proposerCode": "Both", "deal_field_name": "destinationCoordinates", "actualObject": "[dbo].[CollaborativeDeal]", "actualColumn": "destinationCoordinates", "storedType": "[sys].[geography]", "actualType": "[sys].[geography]", "validBinding": true} |
| receivingCoordinates | {"fieldCode": "receivingCoordinates", "proposerCode": "Both", "deal_field_name": "receivingCoordinates", "actualObject": "[dbo].[CollaborativeDeal]", "actualColumn": "receivingCoordinates", "storedType": "[sys].[geography]", "actualType": "[sys].[geography]", "validBinding": true} |

### `DealExecutionStatus`

Довідник восьми штатних станів угоди. Стан не записується в CollaborativeDeal; vCollaborativeDealDetails виводить його з фактів. NULL у read model означає неможливість однозначної класифікації, а не додатковий штатний код. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `dealExecutionStatusCode` | `varchar(64)` | ні | Ключ довідника восьми штатних станів; не фізичний атрибут CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealExecutionStatus` | Первинний ключ: dealExecutionStatusCode ASC. CLUSTERED. |
| `PK_DealExecutionStatus` | Індекс CLUSTERED UNIQUE: dealExecutionStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| AwaitingHandover | {"dealExecutionStatusCode": "AwaitingHandover", "statusDescription": "Угоду сформовано. Очікується передача посилки відправником кур’єру."} |
| AwaitingPaymentAuthorization | {"dealExecutionStatusCode": "AwaitingPaymentAuthorization", "statusDescription": "Очікується авторизація коштів замовника"} |
| AwaitingPaymentMethodSelection | {"dealExecutionStatusCode": "AwaitingPaymentMethodSelection", "statusDescription": "Очікується вибір платіжних методів"} |
| AwaitingPayout | {"dealExecutionStatusCode": "AwaitingPayout", "statusDescription": "Передачу посилки отримувачу підтверджено відповідним секретом. Очікується виплата винагороди кур’єру."} |
| Draft | {"dealExecutionStatusCode": "Draft", "statusDescription": "Чернетка угоди. Умови формуються та погоджуються сторонами. Пов’язані Order зарезервовано."} |
| Failed | {"dealExecutionStatusCode": "Failed", "statusDescription": "Виконання угоди завершилося невдачею."} |
| Fulfilled | {"dealExecutionStatusCode": "Fulfilled", "statusDescription": "Угоду успішно виконано: отримання посилки підтверджено, кур’єр отримав винагороду."} |
| InTransit | {"dealExecutionStatusCode": "InTransit", "statusDescription": "Кур’єр прийняв посилку. Передачу підтверджено відповідним секретом, доставка виконується."} |

### `DealNegotiation`

Ідентичність окремого циклу переговорів у InteractionContext. Існує до укладання; скасування фіксується часом і виконавцем. Після Failed можливий новий цикл у тій самій взаємодії. Створюється через ProposeDealRevision. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `cancelledAtUtc` | `datetime2(7)` | так | UTC-момент скасування; NULL до фіксації скасування. Backend: SELECT=1, UPDATE=0. |
| `cancelledByUserId` | `bigint` | так | Ідентифікатор користувача, який скасував переговори. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. FK: [dbo].[InteractionContext].[interactionContextId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealNegotiation` | Первинний ключ: negotiationId ASC. CLUSTERED. |
| `FK_DealNegotiation_CancelledBy` | Зовнішній ключ: cancelledByUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DealNegotiation_InteractionContext` | Зовнішній ключ: interactionContextId → interactionContextId у [dbo].[InteractionContext]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DealNegotiation_CancellationConsistency` | Обмеження допустимих значень: ([cancelledAtUtc] IS NULL AND [cancelledByUserId] IS NULL OR [cancelledAtUtc] IS NOT NULL AND [cancelledByUserId] IS NOT NULL). |
| `CK_DealNegotiation_CancellationTime` | Обмеження допустимих значень: ([cancelledAtUtc] IS NULL OR [cancelledAtUtc]>=[createdAtUtc]). |
| `PK_DealNegotiation` | Індекс CLUSTERED UNIQUE: negotiationId. |

### `DealParticipantSource`

Довідник джерел ідентичності учасника доставки: сам замовник, довірений зв'язок або телефонне залучення. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantSourceCode` | `varchar(64)` | ні | Код джерела учасника доставки. Backend: SELECT=1, UPDATE=0. |
| `sourceDescription` | `nvarchar(500)` | ні | Текстове пояснення джерела учасника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealParticipantSource` | Первинний ключ: participantSourceCode ASC. CLUSTERED. |
| `PK_DealParticipantSource` | Індекс CLUSTERED UNIQUE: participantSourceCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| DeliveryRequester | {"participantSourceCode": "DeliveryRequester", "sourceDescription": "Замовник доставки"} |
| PhoneParticipant | {"participantSourceCode": "PhoneParticipant", "sourceDescription": "Учасник, залучений за номером телефону"} |
| TrustedConnection | {"participantSourceCode": "TrustedConnection", "sourceDescription": "Довірена особа замовника"} |

### `DealParticipantStatus`

Довідник інтерпретованих станів учасника доставки: Active, Blocked, Pending, Rejected. Стан залежить від джерела і контексту, не зберігається у DealParticipant. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantStatusCode` | `varchar(64)` | ні | Код похідного стану учасника в межах відповідного довідника. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealParticipantStatus` | Первинний ключ: participantStatusCode ASC. CLUSTERED. |
| `PK_DealParticipantStatus` | Індекс CLUSTERED UNIQUE: participantStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Active | {"participantStatusCode": "Active", "statusDescription": "Участь активна для угоди"} |
| Blocked | {"participantStatusCode": "Blocked", "statusDescription": "Участь обмежена через блокування акаунта"} |
| Pending | {"participantStatusCode": "Pending", "statusDescription": "Очікується підтвердження участі"} |
| Rejected | {"participantStatusCode": "Rejected", "statusDescription": "Участь відхилена або припинена"} |

### `DealParticipant`

Стабільна ідентичність учасника доставки з рівно одним із трьох джерел. Не є роллю Sender/Receiver сам по собі; роль визначається редакцією або укладеною угодою. Заміна призначення через нову пропозицію, а не перезапис джерела. Не містить прямого FK до конкретних переговорів; належність перевіряється процедурно. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantId` | `bigint` | ні | Стабільний ID джерела учасника; призначення Sender/Receiver через редакції, не зміною джерела. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `trustedConnectionId` | `bigint` | так | Ідентифікатор довіреного зв'язку як джерела учасника. FK: [dbo].[TrustedConnection].[causedRequestId]. Backend: SELECT=1, UPDATE=0. |
| `phoneConnectionId` | `bigint` | так | Посилання DealParticipant на телефонне залучення DealPhoneParticipant. FK: [dbo].[DealPhoneParticipant].[phoneParticipantId]. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterUserId` | `bigint` | так | Ідентифікатор користувача у ролі замовника, джерело DealParticipant. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealParticipant` | Первинний ключ: participantId ASC. CLUSTERED. |
| `FK_DealParticipant_DeliveryRequester` | Зовнішній ключ: deliveryRequesterUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DealParticipant_PhoneConnection` | Зовнішній ключ: phoneConnectionId → phoneParticipantId у [dbo].[DealPhoneParticipant]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DealParticipant_TrustedConnection` | Зовнішній ключ: trustedConnectionId → causedRequestId у [dbo].[TrustedConnection]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DealParticipant_ExactlyOneSource` | Обмеження допустимих значень: (((case when [trustedConnectionId] IS NOT NULL then (1) else (0) end+case when [phoneConnectionId] IS NOT NULL then (1) else (0) end)+case when [deliveryRequesterUserId] IS NOT NULL then (1) else (0) end)=(1)). |
| `IX_DealParticipant_PhoneConnection` | Індекс NONCLUSTERED: phoneConnectionId. Фільтр: ([phoneConnectionId] IS NOT NULL). |
| `IX_DealParticipant_TrustedConnection` | Індекс NONCLUSTERED: trustedConnectionId. Фільтр: ([trustedConnectionId] IS NOT NULL). |
| `PK_DealParticipant` | Індекс CLUSTERED UNIQUE: participantId. |

### `DealPhoneParticipantStatus`

Довідник станів телефонного залучення: Pending, Active, Rejected. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantStatusCode` | `varchar(64)` | ні | Код похідного стану учасника в межах відповідного довідника. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealPhoneParticipantStatus` | Первинний ключ: participantStatusCode ASC. CLUSTERED. |
| `PK_DealPhoneParticipantStatus` | Індекс CLUSTERED UNIQUE: participantStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Active | {"participantStatusCode": "Active", "statusDescription": "Участь активна для угоди"} |
| Pending | {"participantStatusCode": "Pending", "statusDescription": "Очікується підтвердження участі"} |
| Rejected | {"participantStatusCode": "Rejected", "statusDescription": "Участь відхилена"} |

### `DealPhoneParticipant`

Факт запрошення людини за телефоном, можливе підтвердження з іменем та прізвищем або скасування. Не потребує UserAccount; не тотожний підтвердженню телефону акаунта. Створюється замовником до погодження; зовнішню перевірку номера виконує backend. Не має прямого FK на DealNegotiation. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `phoneParticipantId` | `bigint` | ні | Ідентифікатор факту телефонного залучення. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `phoneNumber` | `nvarchar(32)` | ні | Номер запрошеної особи; не є підтвердженим номером UserAccount. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `cancelledAtUtc` | `datetime2(7)` | так | UTC-момент скасування; NULL до фіксації скасування. Backend: SELECT=1, UPDATE=0. |
| `confirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження відповідного факту; NULL до підтвердження. Backend: SELECT=1, UPDATE=0. |
| `firstName` | `nvarchar(200)` | так | Ім'я учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `lastName` | `nvarchar(200)` | так | Прізвище учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `requestedByUserId` | `bigint` | ні | Ідентифікатор замовника, що ініціював телефонне залучення. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealPhoneParticipant` | Первинний ключ: phoneParticipantId ASC. CLUSTERED. |
| `FK_DealPhoneParticipant_RequestedBy` | Зовнішній ключ: requestedByUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DealPhoneParticipant_CancellationTime` | Обмеження допустимих значень: ([cancelledAtUtc] IS NULL OR [cancelledAtUtc]>=[createdAtUtc]). |
| `CK_DealPhoneParticipant_ConfirmationTime` | Обмеження допустимих значень: ([confirmedAtUtc] IS NULL OR [confirmedAtUtc]>=[createdAtUtc]). |
| `CK_DealPhoneParticipant_ConfirmedIdentity` | Обмеження допустимих значень: ([confirmedAtUtc] IS NULL OR [firstName] IS NOT NULL AND [lastName] IS NOT NULL AND len(Trim([firstName]))>(0) AND len(Trim([lastName]))>(0)). |
| `CK_DealPhoneParticipant_PhoneNumber` | Обмеження допустимих значень: (len(Trim([phoneNumber]))>(0)). |
| `IX_DealPhoneParticipant_PhoneNumber` | Індекс NONCLUSTERED: phoneNumber, requestedByUserId, confirmedAtUtc (INCLUDE), cancelledAtUtc (INCLUDE). |
| `PK_DealPhoneParticipant` | Індекс CLUSTERED UNIQUE: phoneParticipantId. |

### `DealRevisionChange`

Окрема зміна одного дозволеного поля в редакції. Значення зберігається текстом, типізується й перевіряється ProposeDealRevision; UQ не дозволяє повторити поле в межах редакції. Не редагувати історію безпосередньо. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `changeId` | `bigint` | ні | Ідентифікатор окремої зміни поля. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `newFieldValue` | `nvarchar(max)` | ні | Нове текстове значення поля; процедурно перевіряється й реконструюється в цільовий тип. Backend: SELECT=1, UPDATE=0. |
| `fieldCode` | `varchar(64)` | ні | Семантичний код одного з дозволених полів умов. FK: [dbo].[DealEditableFields].[fieldCode]. Backend: SELECT=1, UPDATE=0. |
| `revisionId` | `bigint` | ні | Ідентифікатор редакції умов. FK: [dbo].[DealRevision].[revisionId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealRevisionChange` | Первинний ключ: changeId ASC. CLUSTERED. |
| `UQ_DealRevisionChange_FieldRevision` | Обмеження унікальності: fieldCode ASC, revisionId ASC. NONCLUSTERED. |
| `FK_DealRevisionChange_DealRevision` | Зовнішній ключ: revisionId → revisionId у [dbo].[DealRevision]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DealRevisionChange_EditableField` | Зовнішній ключ: fieldCode → fieldCode у [dbo].[DealEditableFields]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_DealRevisionChange` | Індекс CLUSTERED UNIQUE: changeId. |
| `UQ_DealRevisionChange_FieldRevision` | Індекс NONCLUSTERED UNIQUE: fieldCode, revisionId. |

### `DealRevision`

Факт пропозиції конкретного автора у циклі переговорів. Містить час та ідентичність, а не повний стан умов; vDealRevisionDetails реконструює знімок за попередніми змінами. Порядок createdAtUtc, revisionId. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `revisionId` | `bigint` | ні | Ідентифікатор редакції умов. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. FK: [dbo].[DealNegotiation].[negotiationId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DealRevision` | Первинний ключ: revisionId ASC. CLUSTERED. |
| `FK_DealRevision_Author` | Зовнішній ключ: authorUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DealRevision_DealNegotiation` | Зовнішній ключ: negotiationId → negotiationId у [dbo].[DealNegotiation]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_DealRevision` | Індекс CLUSTERED UNIQUE: revisionId. |

### `DelivererIntentHistory`

Автоматична system-versioned історія DelivererIntent. Зберігає попередні версії атрибутів та UTC-інтервали чинності. Для історичного зрізу використовувати FOR SYSTEM_TIME AS OF на основній таблиці; пряме читання історії показує також фізичні версії нульової тривалості. Не самостійна предметна сутність; прямий запис backend заборонено. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `startingCoordinates` | `geography` | ні | Початкова точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `endCoordinates` | `geography` | ні | Кінцева точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `availableMaxWeight` | `decimal(12,3)` | так | Максимальна вага посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxLength` | `decimal(12,3)` | так | Максимальна довжина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxDepth` | `decimal(12,3)` | так | Максимальна глибина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxHeight` | `decimal(12,3)` | так | Максимальна висота посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `minRewardReceived` | `decimal(18,2)` | так | Нижня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxRewardReceived` | `decimal(18,2)` | так | Верхня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `departureTimeAtUtc` | `datetime2(7)` | ні | Запланований UTC-момент відправлення кур'єра. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `authorDelivererUserId` | `bigint` | ні | Ідентифікатор автора Order кур'єра. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `ix_DelivererIntentHistory` | Індекс CLUSTERED: validFrom, validTo. |

### `DelivererIntent`

Order кур'єра: маршрут, час відправлення, межі місткості та винагороди. Статус публікації відокремлений від доступності. Draft-угода резервує Order; Failed звільняє; Fulfilled остаточно використовує. Скасовані та виконані Order захищені тригером. Звичайні атрибути редагуються в межах ACL; зміни статусу через процедуру. Temporal history. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0. Temporal: [dbo].[DelivererIntentHistory]; retention INFINITE.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `startingCoordinates` | `geography` | ні | Початкова точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=1. |
| `endCoordinates` | `geography` | ні | Кінцева точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=1. |
| `availableMaxWeight` | `decimal(12,3)` | так | Максимальна вага посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=1. |
| `availableMaxLength` | `decimal(12,3)` | так | Максимальна довжина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=1. |
| `availableMaxDepth` | `decimal(12,3)` | так | Максимальна глибина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=1. |
| `availableMaxHeight` | `decimal(12,3)` | так | Максимальна висота посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=1. |
| `minRewardReceived` | `decimal(18,2)` | так | Нижня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=1. |
| `maxRewardReceived` | `decimal(18,2)` | так | Верхня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=1. |
| `departureTimeAtUtc` | `datetime2(7)` | ні | Запланований UTC-момент відправлення кур'єра. Backend: SELECT=1, UPDATE=1. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. FK: [dbo].[OrderStatus].[orderStatusCode]. Backend: SELECT=1, UPDATE=0. |
| `authorDelivererUserId` | `bigint` | ні | Ідентифікатор автора Order кур'єра. FK: [dbo].[Deliverer].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DelivererIntent` | Первинний ключ: delivererIntentId ASC. CLUSTERED. |
| `FK_DelivererIntent_Deliverer` | Зовнішній ключ: authorDelivererUserId → userId у [dbo].[Deliverer]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DelivererIntent_OrderStatus` | Зовнішній ключ: orderStatusCode → orderStatusCode у [dbo].[OrderStatus]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DelivererIntent_Capacity` | Обмеження допустимих значень: (([availableMaxWeight] IS NULL OR [availableMaxWeight]>(0)) AND ([availableMaxLength] IS NULL OR [availableMaxLength]>(0)) AND ([availableMaxDepth] IS NULL OR [availableMaxDepth]>(0)) AND ([availableMaxHeight] IS NULL OR [availableMaxHeight]>(0))). |
| `CK_DelivererIntent_Reward` | Обмеження допустимих значень: (([minRewardReceived] IS NULL OR [minRewardReceived]>=(0)) AND ([maxRewardReceived] IS NULL OR [maxRewardReceived]>=(0)) AND ([minRewardReceived] IS NULL OR [maxRewardReceived] IS NULL OR [minRewardReceived]<=[maxRewardReceived])). |
| `IX_DelivererIntent_Search` | Індекс NONCLUSTERED: orderStatusCode, departureTimeAtUtc, availableMaxWeight (INCLUDE), availableMaxLength (INCLUDE), availableMaxDepth (INCLUDE), availableMaxHeight (INCLUDE), minRewardReceived (INCLUDE), maxRewardReceived (INCLUDE). |
| `PK_DelivererIntent` | Індекс CLUSTERED UNIQUE: delivererIntentId. |
| `SIX_DelivererIntent_End` | Індекс SPATIAL: endCoordinates. Просторовий тип: GEOGRAPHY. |
| `SIX_DelivererIntent_Starting` | Індекс SPATIAL: startingCoordinates. Просторовий тип: GEOGRAPHY. |

### `Deliverer`

Роль кур'єра, ідентифікатор спільний з UserAccount. Блокування ролі відокремлене від блокування акаунта; доступність для публічних операцій також залежить від верифікації. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `registeredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації акаунта або ролі відповідно до сутності. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |
| `isBlocked` | `bit` | ні | Ознака блокування відповідного акаунта або ролі. DEFAULT ((0)). Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_Deliverer` | Первинний ключ: userId ASC. CLUSTERED. |
| `FK_Deliverer_UserAccount` | Зовнішній ключ: userId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_Deliverer` | Індекс CLUSTERED UNIQUE: userId. |

### `DeliveryRequesterIntentHistory`

Автоматична system-versioned історія DeliveryRequesterIntent. Зберігає попередні версії атрибутів та UTC-інтервали чинності. Для історичного зрізу використовувати FOR SYSTEM_TIME AS OF на основній таблиці; пряме читання історії показує також фізичні версії нульової тривалості. Не самостійна предметна сутність; прямий запис backend заборонено. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | ні | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | ні | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `minPriceWithoutCommission` | `decimal(18,2)` | так | Нижня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxPriceWithoutCommission` | `decimal(18,2)` | так | Верхня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. Backend: SELECT=1, UPDATE=0. |
| `authorDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор автора Order замовника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `ix_DeliveryRequesterIntentHistory` | Індекс CLUSTERED: validFrom, validTo. |

### `DeliveryRequesterIntent`

Order замовника: власна посилка, координати отримання/вручення, ціновий діапазон та статус. Складений FK гарантує власника посилки. Доступність визначається окремо; Cancelled та Order з Fulfilled захищені тригером. Зміна статусу через процедуру; temporal history. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0. Temporal: [dbo].[DeliveryRequesterIntentHistory]; retention INFINITE.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | ні | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=1. |
| `destinationCoordinates` | `geography` | ні | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=1. |
| `minPriceWithoutCommission` | `decimal(18,2)` | так | Нижня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=1. |
| `maxPriceWithoutCommission` | `decimal(18,2)` | так | Верхня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=1. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. FK: [dbo].[OrderStatus].[orderStatusCode]. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. FK: [dbo].[DeliveryRequesterShipment].[deliveryRequesterShipmentId]. Backend: SELECT=1, UPDATE=0. |
| `authorDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор автора Order замовника. FK: [dbo].[DeliveryRequester].[userId], [dbo].[DeliveryRequesterShipment].[ownerDeliveryRequesterUserId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DeliveryRequesterIntent` | Первинний ключ: deliveryRequesterIntentId ASC. CLUSTERED. |
| `FK_DeliveryRequesterIntent_Author` | Зовнішній ключ: authorDeliveryRequesterUserId → userId у [dbo].[DeliveryRequester]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DeliveryRequesterIntent_OrderStatus` | Зовнішній ключ: orderStatusCode → orderStatusCode у [dbo].[OrderStatus]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_DeliveryRequesterIntent_OwnedShipment` | Зовнішній ключ: deliveryRequesterShipmentId → deliveryRequesterShipmentId, authorDeliveryRequesterUserId → ownerDeliveryRequesterUserId у [dbo].[DeliveryRequesterShipment]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DeliveryRequesterIntent_Price` | Обмеження допустимих значень: (([minPriceWithoutCommission] IS NULL OR [minPriceWithoutCommission]>=(0)) AND ([maxPriceWithoutCommission] IS NULL OR [maxPriceWithoutCommission]>=(0)) AND ([minPriceWithoutCommission] IS NULL OR [maxPriceWithoutCommission] IS NULL OR [minPriceWithoutCommission]<=[maxPriceWithoutCommission])). |
| `IX_DeliveryRequesterIntent_Search` | Індекс NONCLUSTERED: orderStatusCode, minPriceWithoutCommission, maxPriceWithoutCommission. |
| `PK_DeliveryRequesterIntent` | Індекс CLUSTERED UNIQUE: deliveryRequesterIntentId. |
| `SIX_DeliveryRequesterIntent_Destination` | Індекс SPATIAL: destinationCoordinates. Просторовий тип: GEOGRAPHY. |
| `SIX_DeliveryRequesterIntent_Receiving` | Індекс SPATIAL: receivingCoordinates. Просторовий тип: GEOGRAPHY. |

### `DeliveryRequesterShipmentHistory`

Автоматична system-versioned історія DeliveryRequesterShipment. Зберігає попередні версії атрибутів та UTC-інтервали чинності. Для історичного зрізу використовувати FOR SYSTEM_TIME AS OF на основній таблиці; пряме читання історії показує також фізичні версії нульової тривалості. Не самостійна предметна сутність; прямий запис backend заборонено. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. Backend: SELECT=1, UPDATE=0. |
| `ownerDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор власника посилки у ролі замовника. Backend: SELECT=1, UPDATE=0. |
| `shipmentName` | `nvarchar(200)` | ні | Назва посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDescription` | `nvarchar(2000)` | так | Необов'язковий текстовий опис посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentWeight` | `decimal(12,3)` | ні | Додатна вага посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentLength` | `decimal(12,3)` | ні | Додатна довжина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDepth` | `decimal(12,3)` | ні | Додатна глибина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentHeight` | `decimal(12,3)` | ні | Додатна висота посилки. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `ix_DeliveryRequesterShipmentHistory` | Індекс CLUSTERED: validFrom, validTo. |

### `DeliveryRequesterShipment`

Самостійний опис посилки замовника, назва, необов'язковий опис та вага/габарити. Може існувати без Order. Історія через temporal; власник структурно пов'язаний із замовленням складеним FK. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0. Temporal: [dbo].[DeliveryRequesterShipmentHistory]; retention INFINITE.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `ownerDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор власника посилки у ролі замовника. FK: [dbo].[DeliveryRequester].[userId]. Backend: SELECT=1, UPDATE=0. |
| `shipmentName` | `nvarchar(200)` | ні | Назва посилки. Backend: SELECT=1, UPDATE=1. |
| `shipmentDescription` | `nvarchar(2000)` | так | Необов'язковий текстовий опис посилки. Backend: SELECT=1, UPDATE=1. |
| `shipmentWeight` | `decimal(12,3)` | ні | Додатна вага посилки. Backend: SELECT=1, UPDATE=1. |
| `shipmentLength` | `decimal(12,3)` | ні | Додатна довжина посилки. Backend: SELECT=1, UPDATE=1. |
| `shipmentDepth` | `decimal(12,3)` | ні | Додатна глибина посилки. Backend: SELECT=1, UPDATE=1. |
| `shipmentHeight` | `decimal(12,3)` | ні | Додатна висота посилки. Backend: SELECT=1, UPDATE=1. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=1. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DeliveryRequesterShipment` | Первинний ключ: deliveryRequesterShipmentId ASC. CLUSTERED. |
| `UQ_DeliveryRequesterShipment_IdOwner` | Обмеження унікальності: deliveryRequesterShipmentId ASC, ownerDeliveryRequesterUserId ASC. NONCLUSTERED. |
| `FK_DeliveryRequesterShipment_Owner` | Зовнішній ключ: ownerDeliveryRequesterUserId → userId у [dbo].[DeliveryRequester]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DeliveryRequesterShipment_Dimensions` | Обмеження допустимих значень: ([shipmentWeight]>(0) AND [shipmentLength]>(0) AND [shipmentDepth]>(0) AND [shipmentHeight]>(0)). |
| `CK_DeliveryRequesterShipment_Name` | Обмеження допустимих значень: (len(Trim([shipmentName]))>(0)). |
| `PK_DeliveryRequesterShipment` | Індекс CLUSTERED UNIQUE: deliveryRequesterShipmentId. |
| `UQ_DeliveryRequesterShipment_IdOwner` | Індекс NONCLUSTERED UNIQUE: deliveryRequesterShipmentId, ownerDeliveryRequesterUserId. |

### `DeliveryRequester`

Роль замовника доставки зі спільним userId акаунта; окреме блокування ролі. Публічна доступність потребує активного верифікованого акаунта. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `registeredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації акаунта або ролі відповідно до сутності. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |
| `isBlocked` | `bit` | ні | Ознака блокування відповідного акаунта або ролі. DEFAULT ((0)). Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DeliveryRequester` | Первинний ключ: userId ASC. CLUSTERED. |
| `FK_DeliveryRequester_UserAccount` | Зовнішній ключ: userId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_DeliveryRequester` | Індекс CLUSTERED UNIQUE: userId. |

### `DeliverySecret`

Зашифрований секрет одного етапу та факт його підтвердження кур'єром. Час і виконавець підтвердження узгоджені CHECK. Видача й підтвердження через спеціалізовані процедури; пряме читання backend заборонено. Генерація, шифрування та перевірка QR належать backend. Ефективні права passby_backend (Postflight): SELECT=0, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliverySecretId` | `bigint` | ні | Ідентифікатор секрету одного етапу фізичної доставки. IDENTITY(1,1). Backend: SELECT=0, UPDATE=0. |
| `confirmationTokenEncrypted` | `varbinary(max)` | ні | Зашифрований секрет підтвердження; не повертати у загальному API, пряме читання backend заборонене. Backend: SELECT=0, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=0, UPDATE=0. |
| `confirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження відповідного факту; NULL до підтвердження. Backend: SELECT=0, UPDATE=0. |
| `confirmedByUserId` | `bigint` | так | Ідентифікатор кур'єра, який підтвердив секрет. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=0, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_DeliverySecret` | Первинний ключ: deliverySecretId ASC. CLUSTERED. |
| `FK_DeliverySecret_ConfirmedBy` | Зовнішній ключ: confirmedByUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_DeliverySecret_ConfirmationConsistency` | Обмеження допустимих значень: ([confirmedAtUtc] IS NULL AND [confirmedByUserId] IS NULL OR [confirmedAtUtc] IS NOT NULL AND [confirmedByUserId] IS NOT NULL). |
| `CK_DeliverySecret_ConfirmationTime` | Обмеження допустимих значень: ([confirmedAtUtc] IS NULL OR [confirmedAtUtc]>=[createdAtUtc]). |
| `CK_DeliverySecret_NotEmpty` | Обмеження допустимих значень: (datalength([confirmationTokenEncrypted])>(0)). |
| `PK_DeliverySecret` | Індекс CLUSTERED UNIQUE: deliverySecretId. |

### `IDCardData`

Атрибути валідованої ID-картки, спільний documentId. Персональні дані; не є самостійним доказом актуальної верифікації. Публічний профіль повертає імена за правилами vUserPublicProfile. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `documentId` | `bigint` | ні | Ідентифікатор валідованого документа. FK: [dbo].[ValidatedDocument].[documentId]. Backend: SELECT=1, UPDATE=0. |
| `givenName` | `nvarchar(200)` | ні | Ім'я з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=1. |
| `familyName` | `nvarchar(200)` | ні | Прізвище з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=1. |
| `birthDate` | `date` | ні | Дата народження з даних документа; персональні дані. Backend: SELECT=1, UPDATE=1. |
| `expiresAt` | `date` | ні | Дата закінчення чинності документа, не тотожна validUntilUtc перевірки. Backend: SELECT=1, UPDATE=1. |
| `photoReference` | `nvarchar(2048)` | ні | Посилання на фото документа; персональні дані, не саме зображення. Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_IDCardData` | Первинний ключ: documentId ASC. CLUSTERED. |
| `FK_IDCardData_ValidatedDocument` | Зовнішній ключ: documentId → documentId у [dbo].[ValidatedDocument]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_IDCardData` | Індекс CLUSTERED UNIQUE: documentId. |

### `IdentityVerification`

Історичний факт результату перевірки документа. requestId у межах документа забезпечує ідемпотентність точного повтору; успіх потребує терміну дії. Запис через CreateIdentityVerification; прямий INSERT/UPDATE/DELETE backend заборонено. Актуальність визначається останньою перевіркою. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `verificationId` | `bigint` | ні | Ідентифікатор факту перевірки особи. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `checkedAtUtc` | `datetime2(7)` | ні | UTC-момент виконання перевірки особи, переданий довіреним backend. Backend: SELECT=1, UPDATE=0. |
| `validUntilUtc` | `datetime2(7)` | так | UTC-момент завершення чинності успішної верифікації; NULL для невдалого результату. Backend: SELECT=1, UPDATE=0. |
| `verificationCode` | `varchar(64)` | ні | Код результату перевірки особи з VerificationOutcome. FK: [dbo].[VerificationOutcome].[verificationCode]. Backend: SELECT=1, UPDATE=0. |
| `documentId` | `bigint` | ні | Ідентифікатор валідованого документа. FK: [dbo].[ValidatedDocument].[documentId]. Backend: SELECT=1, UPDATE=0. |
| `requestId` | `uniqueidentifier` | так | Ідемпотентний UUID запиту в межах documentId. Повтор із відмінними кодом/часом/чинністю відхиляється. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_IdentityVerification` | Первинний ключ: verificationId ASC. CLUSTERED. |
| `FK_IdentityVerification_ValidatedDocument` | Зовнішній ключ: documentId → documentId у [dbo].[ValidatedDocument]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_IdentityVerification_VerificationOutcome` | Зовнішній ключ: verificationCode → verificationCode у [dbo].[VerificationOutcome]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_IdentityVerification_OutcomeValidity` | Обмеження допустимих значень: ([verificationCode]='Succeeded' AND [validUntilUtc] IS NOT NULL OR [verificationCode]<>'Succeeded' AND [validUntilUtc] IS NULL). |
| `IX_IdentityVerification_DocumentLatest` | Індекс NONCLUSTERED: documentId, checkedAtUtc DESC, verificationId DESC, verificationCode (INCLUDE), validUntilUtc (INCLUDE). |
| `PK_IdentityVerification` | Індекс CLUSTERED UNIQUE: verificationId. |
| `UX_IdentityVerification_Document_Request` | Індекс NONCLUSTERED UNIQUE: documentId, requestId. Фільтр: ([requestId] IS NOT NULL). |

### `InteractionContext`

Контекст взаємодії двох Order із ініціатором, часом і статусом Unilateral/Mutual/Rejected. Може містити послідовні цикли переговорів. Не є самою угодою; кілька контекстів однієї пари Order не заборонені. Архівність і доступ до чату похідні. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `interactionStartAtUtc` | `datetime2(7)` | ні | UTC-момент створення взаємодії; використовується для вибору історичних політик. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. FK: [dbo].[DelivererIntent].[delivererIntentId]. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. FK: [dbo].[DeliveryRequesterIntent].[deliveryRequesterIntentId]. Backend: SELECT=1, UPDATE=0. |
| `requestInitiatorCode` | `varchar(64)` | ні | Роль ініціатора взаємодії. FK: [dbo].[RequestInitiator].[requestInitiatorCode]. Backend: SELECT=1, UPDATE=0. |
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. DEFAULT ('Unilateral'). FK: [dbo].[InteractionStatus].[interactionStatusCode]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_InteractionContext` | Первинний ключ: interactionContextId ASC. CLUSTERED. |
| `FK_InteractionContext_DelivererIntent` | Зовнішній ключ: delivererIntentId → delivererIntentId у [dbo].[DelivererIntent]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_InteractionContext_DeliveryRequesterIntent` | Зовнішній ключ: deliveryRequesterIntentId → deliveryRequesterIntentId у [dbo].[DeliveryRequesterIntent]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_InteractionContext_InteractionStatus` | Зовнішній ключ: interactionStatusCode → interactionStatusCode у [dbo].[InteractionStatus]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_InteractionContext_RequestInitiator` | Зовнішній ключ: requestInitiatorCode → requestInitiatorCode у [dbo].[RequestInitiator]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `IX_InteractionContext_DelivererIntent` | Індекс NONCLUSTERED: delivererIntentId, interactionStatusCode. |
| `IX_InteractionContext_DeliveryRequesterIntent` | Індекс NONCLUSTERED: deliveryRequesterIntentId, interactionStatusCode. |
| `PK_InteractionContext` | Індекс CLUSTERED UNIQUE: interactionContextId. |

### `InteractionParticipantRole`

Ролі учасників взаємодії: Deliverer, DeliveryRequester, ThirdParty; не тотожні Sender/Receiver. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionParticipantRoleCode` | `varchar(64)` | ні | Роль у взаємодії: Deliverer, DeliveryRequester або ThirdParty. Backend: SELECT=1, UPDATE=0. |
| `roleDescription` | `nvarchar(500)` | ні | Текстове пояснення ролі учасника взаємодії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_InteractionParticipantRole` | Первинний ключ: interactionParticipantRoleCode ASC. CLUSTERED. |
| `PK_InteractionParticipantRole` | Індекс CLUSTERED UNIQUE: interactionParticipantRoleCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Deliverer | {"interactionParticipantRoleCode": "Deliverer", "roleDescription": "Кур’єр"} |
| DeliveryRequester | {"interactionParticipantRoleCode": "DeliveryRequester", "roleDescription": "Замовник доставки"} |
| ThirdParty | {"interactionParticipantRoleCode": "ThirdParty", "roleDescription": "Залучений учасник доставки"} |

### `InteractionStatus`

Довідник станів контексту: Unilateral, Mutual, Rejected. Архівність не є окремим фізичним статусом. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_InteractionStatus` | Первинний ключ: interactionStatusCode ASC. CLUSTERED. |
| `PK_InteractionStatus` | Індекс CLUSTERED UNIQUE: interactionStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Mutual | {"interactionStatusCode": "Mutual", "statusDescription": "Двостороння взаємодія, погоджена другою стороною."} |
| Rejected | {"interactionStatusCode": "Rejected", "statusDescription": "Взаємодію відхилено або закрито через недоступність Order"} |
| Unilateral | {"interactionStatusCode": "Unilateral", "statusDescription": "Одностороння взаємодія, породжена ініціатором."} |

### `MerchantAccount`

Ідентичність облікового запису платіжного провайдера, код провайдера й зовнішнє посилання. Пов'язує платіжні спроби з merchant; не зберігає ключі API. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `merchantAccountId` | `bigint` | ні | Ідентифікатор облікового запису платіжного провайдера. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `providerCode` | `varchar(64)` | ні | Семантичний код зовнішнього провайдера. Backend: SELECT=1, UPDATE=0. |
| `externalAccountReference` | `nvarchar(200)` | ні | Зовнішнє посилання на merchant account у провайдера. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_MerchantAccount` | Первинний ключ: merchantAccountId ASC. CLUSTERED. |
| `UQ_MerchantAccount_ProviderReference` | Обмеження унікальності: providerCode ASC, externalAccountReference ASC. NONCLUSTERED. |
| `CK_MerchantAccount_ExternalReference` | Обмеження допустимих значень: (len(Trim([externalAccountReference]))>(0)). |
| `CK_MerchantAccount_ProviderCode` | Обмеження допустимих значень: (len(Trim([providerCode]))>(0)). |
| `PK_MerchantAccount` | Індекс CLUSTERED UNIQUE: merchantAccountId. |
| `UQ_MerchantAccount_ProviderReference` | Індекс NONCLUSTERED UNIQUE: providerCode, externalAccountReference. |

### `OrderStatus`

Довідник фізичних станів Order: Draft, Private, Published, Cancelled. Fulfilled виводиться з пов'язаної угоди, Published не гарантує фактичної доступності. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `statusDescription` | `nvarchar(500)` | ні | Текстове пояснення коду відповідного довідника. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_OrderStatus` | Первинний ключ: orderStatusCode ASC. CLUSTERED. |
| `PK_OrderStatus` | Індекс CLUSTERED UNIQUE: orderStatusCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Cancelled | {"orderStatusCode": "Cancelled", "statusDescription": "Скасований Order. Фінальний незмінний стан."} |
| Draft | {"orderStatusCode": "Draft", "statusDescription": "Незавершена чернетка Order."} |
| Private | {"orderStatusCode": "Private", "statusDescription": "Сформований неопублікований Order."} |
| Published | {"orderStatusCode": "Published", "statusDescription": "Опублікований Order. Фактична доступність визначається окремо."} |

### `ParticipantRole`

Фізичні ролі відправника Sender та отримувача Receiver; кур'єр визначається з InteractionContext. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantRoleCode` | `varchar(64)` | ні | Фізична роль Sender або Receiver. Backend: SELECT=1, UPDATE=0. |
| `participantDescription` | `nvarchar(500)` | ні | Текстове пояснення фізичної ролі. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_ParticipantRole` | Первинний ключ: participantRoleCode ASC. CLUSTERED. |
| `PK_ParticipantRole` | Індекс CLUSTERED UNIQUE: participantRoleCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Receiver | {"participantRoleCode": "Receiver", "participantDescription": "Отримувач посилки"} |
| Sender | {"participantRoleCode": "Sender", "participantDescription": "Відправник посилки"} |

### `PasswordCredential`

Облікові дані пароля: хеш, час створення і зміни. Не зберігає відкритий пароль; політика хешування та перевірка належать backend. Переприв'язування credentialId не є штатним способом зміни пароля. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `credentialId` | `bigint` | ні | Ідентифікатор облікових даних пароля. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `passwordHash` | `nvarchar(1024)` | ні | Хеш пароля; чутливі облікові дані, не відкритий пароль. Backend: SELECT=1, UPDATE=1. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |
| `changedAtUtc` | `datetime2(7)` | ні | UTC-момент останньої зміни облікових даних пароля. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_PasswordCredential` | Первинний ключ: credentialId ASC. CLUSTERED. |
| `PK_PasswordCredential` | Індекс CLUSTERED UNIQUE: credentialId. |

### `PaymentOperationType`

Нормативні типи платіжних операцій і наступний крок: Authorization → Settlement → CourierPayout. AuthorizationCancellation та PaymentRefund окремі завершальні гілки. nextOperationCode не є дозволом виконувати зовнішню операцію без перевірок. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `operationCode` | `varchar(64)` | ні | Внутрішній тип фінансової операції. Backend: SELECT=1, UPDATE=0. |
| `operationDescription` | `nvarchar(500)` | ні | Текстове пояснення типу фінансової операції. Backend: SELECT=1, UPDATE=0. |
| `nextOperationCode` | `varchar(64)` | так | Нормативний наступний тип операції; NULL означає кінець відповідної гілки. FK: [dbo].[PaymentOperationType].[operationCode]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_PaymentOperationType` | Первинний ключ: operationCode ASC. CLUSTERED. |
| `FK_PaymentOperationType_NextOperation` | Зовнішній ключ: nextOperationCode → operationCode у [dbo].[PaymentOperationType]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_PaymentOperationType_NotSelfReferencing` | Обмеження допустимих значень: ([nextOperationCode] IS NULL OR [nextOperationCode]<>[operationCode]). |
| `PK_PaymentOperationType` | Індекс CLUSTERED UNIQUE: operationCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Authorization | {"operationCode": "Authorization", "operationDescription": "Авторизація та резервування коштів замовника", "nextOperationCode": "Settlement"} |
| AuthorizationCancellation | {"operationCode": "AuthorizationCancellation", "operationDescription": "Скасування резервування коштів", "nextOperationCode": null} |
| CourierPayout | {"operationCode": "CourierPayout", "operationDescription": "Виплата винагороди кур’єру", "nextOperationCode": null} |
| PaymentRefund | {"operationCode": "PaymentRefund", "operationDescription": "Повернення раніше списаних коштів", "nextOperationCode": null} |
| Settlement | {"operationCode": "Settlement", "operationDescription": "Списання зарезервованих коштів", "nextOperationCode": "CourierPayout"} |

### `PricingPolicyHistory`

Автоматична system-versioned історія PricingPolicy. Зберігає попередні версії атрибутів та UTC-інтервали чинності. Для історичного зрізу використовувати FOR SYSTEM_TIME AS OF на основній таблиці; пряме читання історії показує також фізичні версії нульової тривалості. Не самостійна предметна сутність; прямий запис backend заборонено. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `pricingPolicyId` | `bigint` | ні | Ідентифікатор запису тарифної політики. Backend: SELECT=1, UPDATE=0. |
| `commissionRate` | `decimal(9,6)` | ні | Частка комісії від 0 до 1 (0.10 = 10%). Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `ix_PricingPolicyHistory` | Індекс CLUSTERED: validFrom, validTo. |

### `PricingPolicy`

Темпоральна ставка комісії (частка 0..1). Тригер забороняє INSERT/DELETE; штатно змінюється ставка через UPDATE. vDealPaymentState бере історичну ставку на interactionStartAtUtc, не agreedAtUtc. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0. Temporal: [dbo].[PricingPolicyHistory]; retention INFINITE.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `pricingPolicyId` | `bigint` | ні | Ідентифікатор запису тарифної політики. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `commissionRate` | `decimal(9,6)` | ні | Частка комісії від 0 до 1 (0.10 = 10%). Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_PricingPolicy` | Первинний ключ: pricingPolicyId ASC. CLUSTERED. |
| `CK_PricingPolicy_CommissionRate` | Обмеження допустимих значень: ([commissionRate]>=(0) AND [commissionRate]<=(1)). |
| `PK_PricingPolicy` | Індекс CLUSTERED UNIQUE: pricingPolicyId. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| 1 | {"pricingPolicyId": 1, "commissionRate": 0.1} |

### `RequestInitiator`

Довідник сторін, які можуть ініціювати взаємодію: Deliverer, DeliveryRequester. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `requestInitiatorCode` | `varchar(64)` | ні | Роль ініціатора взаємодії. Backend: SELECT=1, UPDATE=0. |
| `initiatorDescription` | `nvarchar(500)` | ні | Текстове пояснення ролі ініціатора. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_RequestInitiator` | Первинний ключ: requestInitiatorCode ASC. CLUSTERED. |
| `PK_RequestInitiator` | Індекс CLUSTERED UNIQUE: requestInitiatorCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| Deliverer | {"requestInitiatorCode": "Deliverer", "initiatorDescription": "Кур’єр є ініціатором взаємодії."} |
| DeliveryRequester | {"requestInitiatorCode": "DeliveryRequester", "initiatorDescription": "Замовник перевезення є ініціатором взаємодії."} |

### `ReviewToUser`

Факт відгуку між основними сторонами завершеної угоди. Оцінка 1..5, необов'язковий коментар, унікальність negotiationId+authorUserId. Запис через CreateReviewToUser; рейтинг обчислюється за відгуками. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `reviewId` | `bigint` | ні | Ідентифікатор відгуку. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `comment` | `nvarchar(2000)` | так | Необов'язковий текст відгуку. Backend: SELECT=1, UPDATE=0. |
| `rating` | `tinyint` | ні | Оцінка від 1 до 5. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `targetUserId` | `bigint` | ні | Ідентифікатор адресата відгуку. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. FK: [dbo].[CollaborativeDeal].[negotiationId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_ReviewToUser` | Первинний ключ: reviewId ASC. CLUSTERED. |
| `UQ_ReviewToUser_DealAuthor` | Обмеження унікальності: negotiationId ASC, authorUserId ASC. NONCLUSTERED. |
| `FK_ReviewToUser_Author` | Зовнішній ключ: authorUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_ReviewToUser_CollaborativeDeal` | Зовнішній ключ: negotiationId → negotiationId у [dbo].[CollaborativeDeal]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_ReviewToUser_Target` | Зовнішній ключ: targetUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_ReviewToUser_Comment` | Обмеження допустимих значень: ([comment] IS NULL OR len(Trim([comment]))>(0)). |
| `CK_ReviewToUser_DifferentUsers` | Обмеження допустимих значень: ([targetUserId]<>[authorUserId]). |
| `CK_ReviewToUser_Rating` | Обмеження допустимих значень: ([rating]>=(1) AND [rating]<=(5)). |
| `IX_ReviewToUser_TargetCreatedAt` | Індекс NONCLUSTERED: targetUserId, createdAtUtc DESC, reviewId DESC, rating (INCLUDE), authorUserId (INCLUDE), negotiationId (INCLUDE). |
| `PK_ReviewToUser` | Індекс CLUSTERED UNIQUE: reviewId. |
| `UQ_ReviewToUser_DealAuthor` | Індекс NONCLUSTERED UNIQUE: negotiationId, authorUserId. |

### `SelectedPaymentMethod`

Історія виборів платіжного методу основною стороною погодженої угоди. Вибір власного невимкненого методу через SelectDealPaymentMethod до авторизації. Останній вибір визначається за часом та ID; вимкнення не повертає попередню картку автоматично. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `choicedPaymentMethodId` | `bigint` | ні | Ідентифікатор факту вибору методу; розв'язує однакові часові позначки. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `paymentMethodId` | `bigint` | ні | Ідентифікатор платіжного методу користувача. FK: [dbo].[UserPaymentMethod].[paymentMethodId]. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. FK: [dbo].[CollaborativeDeal].[negotiationId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_SelectedPaymentMethod` | Первинний ключ: choicedPaymentMethodId ASC. CLUSTERED. |
| `FK_SelectedPaymentMethod_CollaborativeDeal` | Зовнішній ключ: negotiationId → negotiationId у [dbo].[CollaborativeDeal]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_SelectedPaymentMethod_PaymentMethod` | Зовнішній ключ: paymentMethodId → paymentMethodId у [dbo].[UserPaymentMethod]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `IX_SelectedPaymentMethod_Deal` | Індекс NONCLUSTERED: negotiationId, createdAtUtc DESC, choicedPaymentMethodId DESC, paymentMethodId (INCLUDE). |
| `PK_SelectedPaymentMethod` | Індекс CLUSTERED UNIQUE: choicedPaymentMethodId. |

### `TrustedConnectionRequest`

Факт надісланого запиту між двома користувачами; відхилення позначається виконавцем. Чернетки запитів не зберігаються. Прийняття породжує TrustedConnection зі спільним PK/FK. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `requestId` | `bigint` | ні | Ідентифікатор запиту довіри, на який посилається TrustedConnection.causedRequestId. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createAtUtc` | `datetime2(7)` | ні | UTC-момент створення запиту довіри (історичне написання назви). DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `rejectedByUserId` | `bigint` | так | Ідентифікатор сторони, яка відхилила запит довіри; NULL до відхилення. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `senderUserId` | `bigint` | ні | Ідентифікатор відправника запиту довіри. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `receiverUserId` | `bigint` | ні | Ідентифікатор отримувача запиту довіри. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_TrustedConnectionRequest` | Первинний ключ: requestId ASC. CLUSTERED. |
| `FK_TrustedConnectionRequest_Receiver` | Зовнішній ключ: receiverUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_TrustedConnectionRequest_RejectedBy` | Зовнішній ключ: rejectedByUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_TrustedConnectionRequest_Sender` | Зовнішній ключ: senderUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_TrustedConnectionRequest_DifferentUsers` | Обмеження допустимих значень: ([senderUserId]<>[receiverUserId]). |
| `CK_TrustedConnectionRequest_RejectedBy` | Обмеження допустимих значень: ([rejectedByUserId] IS NULL OR ([rejectedByUserId]=[receiverUserId] OR [rejectedByUserId]=[senderUserId])). |
| `IX_TrustedConnectionRequest_ReceiverSender` | Індекс NONCLUSTERED: receiverUserId, senderUserId, rejectedByUserId (INCLUDE), createAtUtc (INCLUDE). |
| `IX_TrustedConnectionRequest_SenderReceiver` | Індекс NONCLUSTERED: senderUserId, receiverUserId, rejectedByUserId (INCLUDE), createAtUtc (INCLUDE). |
| `PK_TrustedConnectionRequest` | Індекс CLUSTERED UNIQUE: requestId. |

### `TrustedConnection`

Факт прийнятого запиту, створення й можливого припинення з виконавцем. Історія не видаляється; активність виводиться. Необхідна перевірка конфлікту з активними погодженими угодами при припиненні. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `causedRequestId` | `bigint` | ні | Ідентифікатор прийнятого запиту, що одночасно є PK довіреного зв'язку. FK: [dbo].[TrustedConnectionRequest].[requestId]. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `terminatedAtUtc` | `datetime2(7)` | так | UTC-момент припинення довіреного зв'язку; NULL для неприпиненого. Backend: SELECT=1, UPDATE=0. |
| `terminatedByUserId` | `bigint` | так | Ідентифікатор сторони, яка припинила довірений зв'язок. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_TrustedConnection` | Первинний ключ: causedRequestId ASC. CLUSTERED. |
| `FK_TrustedConnection_CausedRequest` | Зовнішній ключ: causedRequestId → requestId у [dbo].[TrustedConnectionRequest]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_TrustedConnection_TerminatedBy` | Зовнішній ключ: terminatedByUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_TrustedConnection_TerminationConsistency` | Обмеження допустимих значень: ([terminatedAtUtc] IS NULL AND [terminatedByUserId] IS NULL OR [terminatedAtUtc] IS NOT NULL AND [terminatedByUserId] IS NOT NULL). |
| `CK_TrustedConnection_TerminationTime` | Обмеження допустимих значень: ([terminatedAtUtc] IS NULL OR [terminatedAtUtc]>=[createdAtUtc]). |
| `PK_TrustedConnection` | Індекс CLUSTERED UNIQUE: causedRequestId. |

### `UserAccount`

Ідентичність акаунта: email, credential, телефон, час підтвердження, реєстрація та блокування. Підтвердження телефону через ConfirmUserPhoneNumber після зовнішньої перевірки; унікальність лише підтверджених номерів. Ролі, документи, верифікації та налаштування окремі. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `credentialId` | `bigint` | ні | Ідентифікатор облікових даних пароля. FK: [dbo].[PasswordCredential].[credentialId]. Backend: SELECT=1, UPDATE=0. |
| `emailAddress` | `nvarchar(320)` | ні | Адреса електронної пошти акаунта; не публічний атрибут. Backend: SELECT=1, UPDATE=1. |
| `phoneNumber` | `nvarchar(32)` | так | Номер акаунта; формат E.164 та унікальність примусові для підтверджених номерів. Пряме підтвердження заборонено backend. Backend: SELECT=1, UPDATE=0. |
| `registeredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації акаунта або ролі відповідно до сутності. Backend: SELECT=1, UPDATE=1. |
| `isBlocked` | `bit` | ні | Ознака блокування відповідного акаунта або ролі. DEFAULT ((0)). Backend: SELECT=1, UPDATE=1. |
| `phoneConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження номера акаунта; NULL означає непідтверджений номер. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_UserAccount` | Первинний ключ: userId ASC. CLUSTERED. |
| `UQ_UserAccount_CredentialId` | Обмеження унікальності: credentialId ASC. NONCLUSTERED. |
| `UQ_UserAccount_EmailAddress` | Обмеження унікальності: emailAddress ASC. NONCLUSTERED. |
| `FK_UserAccount_PasswordCredential` | Зовнішній ключ: credentialId → credentialId у [dbo].[PasswordCredential]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_UserAccount_ConfirmedPhoneFormat` | Обмеження допустимих значень: ([phoneConfirmedAtUtc] IS NULL OR [phoneNumber] IS NOT NULL AND (datalength([phoneNumber])>=(6) AND datalength([phoneNumber])<=(32)) AND datalength([phoneNumber])=len([phoneNumber])*(2) AND left([phoneNumber],(1))=N'+' AND (substring([phoneNumber],(2),(1))) collate Latin1_General_100_BIN2 like N'[1-9]' AND NOT (substring([phoneNumber],(2),(32))) collate Latin1_General_100_BIN2 like N'%[^0-9]%'). |
| `CK_UserAccount_PhoneConfirmation` | Обмеження допустимих значень: ([phoneConfirmedAtUtc] IS NULL OR [phoneNumber] IS NOT NULL). |
| `PK_UserAccount` | Індекс CLUSTERED UNIQUE: userId. |
| `UQ_UserAccount_CredentialId` | Індекс NONCLUSTERED UNIQUE: credentialId. |
| `UQ_UserAccount_EmailAddress` | Індекс NONCLUSTERED UNIQUE: emailAddress. |
| `UX_UserAccount_PhoneNumber` | Індекс NONCLUSTERED UNIQUE: phoneNumber. Фільтр: ([phoneNumber] IS NOT NULL). |

### `UserMessage`

Факт повідомлення автора в контексті взаємодії. SendUserMessage перевіряє автора, політику чату, архівність та належність третьої особи. Прямий запис backend обмежений. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userMessageId` | `bigint` | ні | Ідентифікатор повідомлення. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `userMessageText` | `nvarchar(max)` | ні | Текст повідомлення. Backend: SELECT=1, UPDATE=0. |
| `sentAtUtc` | `datetime2(7)` | ні | UTC-момент надсилання повідомлення. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. FK: [dbo].[InteractionContext].[interactionContextId]. Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_UserMessage` | Первинний ключ: userMessageId ASC. CLUSTERED. |
| `FK_UserMessage_Author` | Зовнішній ключ: authorUserId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_UserMessage_InteractionContext` | Зовнішній ключ: interactionContextId → interactionContextId у [dbo].[InteractionContext]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `IX_UserMessage_Context_SentAt` | Індекс NONCLUSTERED: interactionContextId, sentAtUtc, userMessageId. |
| `IX_UserMessage_InteractionContextId` | Індекс NONCLUSTERED: interactionContextId. |
| `PK_UserMessage` | Індекс CLUSTERED UNIQUE: userMessageId. |

### `UserPaymentMethod`

Метод оплати власника: маскований номер, тип та токени провайдера, час вимкнення. Вимкнення не видаляє історію виборів/платежів. vUserPaymentMethodDetails не повертає токени; захист токенів та перевірка методу у WFP належать backend. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `paymentMethodId` | `bigint` | ні | Ідентифікатор платіжного методу користувача. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `maskedCardNumber` | `varchar(32)` | ні | Маскований номер картки, не повний PAN. Backend: SELECT=1, UPDATE=1. |
| `cardType` | `varchar(40)` | ні | Тип картки, отриманий із платіжних реквізитів. Backend: SELECT=1, UPDATE=1. |
| `recToken` | `nvarchar(512)` | так | Токен платіжного провайдера для повторного використання методу; чутливий, не публікувати. Backend: SELECT=1, UPDATE=1. |
| `rec2Token` | `nvarchar(512)` | так | Токен платіжного провайдера для відповідного сценарію виплати; чутливий, не публікувати. Backend: SELECT=1, UPDATE=1. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |
| `disabledAtUtc` | `datetime2(7)` | так | UTC-момент вимкнення платіжного методу; NULL означає локально активний метод. Backend: SELECT=1, UPDATE=1. |
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_UserPaymentMethod` | Первинний ключ: paymentMethodId ASC. CLUSTERED. |
| `FK_UserPaymentMethod_UserAccount` | Зовнішній ключ: userId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_UserPaymentMethod_DisabledAtUtc` | Обмеження допустимих значень: ([disabledAtUtc] IS NULL OR [disabledAtUtc]>=[createdAtUtc]). |
| `IX_UserPaymentMethod_User` | Індекс NONCLUSTERED: userId, disabledAtUtc, createdAtUtc DESC. |
| `PK_UserPaymentMethod` | Індекс CLUSTERED UNIQUE: paymentMethodId. |

### `UserSettings`

Персональна політика публікації Order: 0 Manual, 1 Automatic; явний Draft має пріоритет. Створюється тригером при реєстрації; зміна не перепубліковує наявні Order. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |
| `orderPublishingPolicy` | `bit` | ні | 0 Manual → Private; 1 Automatic → Published для сформованого Order; Draft має пріоритет. DEFAULT ((0)). Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_UserSettings` | Первинний ключ: userId ASC. CLUSTERED. |
| `FK_UserSettings_UserAccount` | Зовнішній ключ: userId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `PK_UserSettings` | Індекс CLUSTERED UNIQUE: userId. |

### `ValidatedDocument`

Валідований документ користувача у конкретного провайдера, зовнішнє посилання та час валідації. Не означає поточну успішну верифікацію особи. Backend може читати/додавати, але не змінювати чи видаляти записи за поточною ACL. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `documentId` | `bigint` | ні | Ідентифікатор валідованого документа. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `documentReference` | `nvarchar(512)` | ні | Зовнішнє посилання на документ у провайдера; чутливий реквізит. Backend: SELECT=1, UPDATE=1. |
| `validatedAtUtc` | `datetime2(7)` | ні | UTC-момент валідації документа у провайдера. Backend: SELECT=1, UPDATE=1. |
| `verificationProviderId` | `bigint` | ні | Ідентифікатор провайдера, з яким пов'язана валідація документа. FK: [dbo].[VerificationProvider].[providerId]. Backend: SELECT=1, UPDATE=0. |
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. FK: [dbo].[UserAccount].[userId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_ValidatedDocument` | Первинний ключ: documentId ASC. CLUSTERED. |
| `UQ_ValidatedDocument_Provider_DocumentReference` | Обмеження унікальності: verificationProviderId ASC, documentReference ASC. NONCLUSTERED. |
| `FK_ValidatedDocument_UserAccount` | Зовнішній ключ: userId → userId у [dbo].[UserAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_ValidatedDocument_VerificationProvider` | Зовнішній ключ: verificationProviderId → providerId у [dbo].[VerificationProvider]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `IX_ValidatedDocument_User` | Індекс NONCLUSTERED: userId, documentId. |
| `PK_ValidatedDocument` | Індекс CLUSTERED UNIQUE: documentId. |
| `UQ_ValidatedDocument_Provider_DocumentReference` | Індекс NONCLUSTERED UNIQUE: verificationProviderId, documentReference. |

### `VerificationOutcome`

Довідник результатів верифікації: Succeeded, DocumentExpired, DocumentRevoked, IdentityMismatch, ProviderUnavailable. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `verificationCode` | `varchar(64)` | ні | Код результату перевірки особи з VerificationOutcome. Backend: SELECT=1, UPDATE=0. |
| `outcomeDescription` | `nvarchar(1000)` | ні | Текстове пояснення результату верифікації. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_VerificationOutcome` | Первинний ключ: verificationCode ASC. CLUSTERED. |
| `PK_VerificationOutcome` | Індекс CLUSTERED UNIQUE: verificationCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| DocumentExpired | {"verificationCode": "DocumentExpired", "outcomeDescription": "Документ прострочений"} |
| DocumentRevoked | {"verificationCode": "DocumentRevoked", "outcomeDescription": "Документ відкликано"} |
| IdentityMismatch | {"verificationCode": "IdentityMismatch", "outcomeDescription": "Особа не відповідає документу"} |
| ProviderUnavailable | {"verificationCode": "ProviderUnavailable", "outcomeDescription": "Зовнішня система недоступна"} |
| Succeeded | {"verificationCode": "Succeeded", "outcomeDescription": "Особу успішно верифіковано"} |

### `VerificationProvider`

Довідник провайдерів верифікації; MockBank є тестовою симуляцією. isEnabled описує доступність конфігурації, а зовнішній виклик і його достовірність належать backend. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=1, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `providerId` | `bigint` | ні | Ідентифікатор провайдера верифікації. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `providerCode` | `varchar(64)` | ні | Семантичний код зовнішнього провайдера. Backend: SELECT=1, UPDATE=1. |
| `providerName` | `nvarchar(200)` | ні | Назва провайдера верифікації. Backend: SELECT=1, UPDATE=1. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=1. |
| `isEnabled` | `bit` | ні | Ознака доступності конфігурації провайдера. Backend: SELECT=1, UPDATE=1. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_VerificationProvider` | Первинний ключ: providerId ASC. CLUSTERED. |
| `UQ_VerificationProvider_Code` | Обмеження унікальності: providerCode ASC. NONCLUSTERED. |
| `PK_VerificationProvider` | Індекс CLUSTERED UNIQUE: providerId. |
| `UQ_VerificationProvider_Code` | Індекс NONCLUSTERED UNIQUE: providerCode. |

Довідникові дані на момент Postflight:

| Код/ID | Значення |
|---|---|
| MockBank | {"providerCode": "MockBank", "providerId": 1, "providerName": "Симуляція банківської перевірки", "isEnabled": true} |

### `WFPOperationAttempt`

Історичний запис отриманого результату звернення WayForPay: тип, merchant, суми, валюта, зовнішні реквізити та статус. Не є журналом ініціації або гарантією exactly-once. CreatePaymentOperationAttempt реєструє факт; views діагностують суперечності. Немає прямого FK на конкретний вибір методу чи вихідну операцію повернення. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `attemptId` | `bigint` | ні | Ідентифікатор зареєстрованої платіжної спроби. IDENTITY(1,1). Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. DEFAULT (sysutcdatetime()). Backend: SELECT=1, UPDATE=0. |
| `wfpOperationType` | `varchar(64)` | ні | Тип зовнішньої операції WayForPay, відмінний від внутрішнього operationCode. Backend: SELECT=1, UPDATE=0. |
| `wfpTransactionStatus` | `varchar(64)` | так | Статус транзакції, повідомлений WayForPay; інтерпретується разом з іншими реквізитами. Backend: SELECT=1, UPDATE=0. |
| `wfpReasonCode` | `int` | так | Код причини/результату WayForPay. Backend: SELECT=1, UPDATE=0. |
| `wfpReason` | `nvarchar(max)` | так | Текст причини/результату, повідомлений WayForPay. Backend: SELECT=1, UPDATE=0. |
| `requestedAmount` | `decimal(18,2)` | ні | Сума зовнішньої платіжної операції, запитана backend. Backend: SELECT=1, UPDATE=0. |
| `confirmedAmount` | `decimal(18,2)` | так | Сума, підтверджена провайдером; NULL якщо не отримана. Backend: SELECT=1, UPDATE=0. |
| `currency` | `char(3)` | ні | Трилітерний код валюти; для погодженої угоди UAH. Backend: SELECT=1, UPDATE=0. |
| `wfpAuthCode` | `varchar(64)` | так | Код авторизації, повідомлений WayForPay; чутливий зовнішній реквізит. Backend: SELECT=1, UPDATE=0. |
| `wfpProcessingDateUtc` | `datetime2(7)` | так | UTC-момент обробки за даними провайдера. Backend: SELECT=1, UPDATE=0. |
| `responseReceivedAtUtc` | `datetime2(7)` | так | UTC-момент отримання відповіді провайдера backend. Backend: SELECT=1, UPDATE=0. |
| `orderReference` | `nvarchar(100)` | ні | Зовнішнє посилання на замовлення/фінансову операцію; для погодженої угоди генерується GUID. Backend: SELECT=1, UPDATE=0. |
| `wfpFee` | `decimal(18,2)` | так | Комісія провайдера з відповіді WFP, не ставка PricingPolicy. Backend: SELECT=1, UPDATE=0. |
| `maskedCardNumber` | `varchar(32)` | так | Маскований номер картки, не повний PAN. Backend: SELECT=1, UPDATE=0. |
| `cardType` | `varchar(40)` | так | Тип картки, отриманий із платіжних реквізитів. Backend: SELECT=1, UPDATE=0. |
| `paymentSystem` | `varchar(64)` | так | Платіжна система, повідомлена провайдером. Backend: SELECT=1, UPDATE=0. |
| `attemptStatusCode` | `varchar(64)` | ні | Код заявленого результату звернення до платіжного провайдера; не самостійна гарантія успішності. FK: [dbo].[AttemptStatus].[attemptStatusCode]. Backend: SELECT=1, UPDATE=0. |
| `merchantAccountId` | `bigint` | ні | Ідентифікатор облікового запису платіжного провайдера. FK: [dbo].[MerchantAccount].[merchantAccountId]. Backend: SELECT=1, UPDATE=0. |
| `operationCode` | `varchar(64)` | ні | Внутрішній тип фінансової операції. FK: [dbo].[PaymentOperationType].[operationCode]. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. FK: [dbo].[CollaborativeDeal].[negotiationId]. Backend: SELECT=1, UPDATE=0. |

Обмеження та індекси:

| Назва | Реалізація |
|---|---|
| `PK_WFPOperationAttempt` | Первинний ключ: attemptId ASC. CLUSTERED. |
| `FK_WFPOperationAttempt_AttemptStatus` | Зовнішній ключ: attemptStatusCode → attemptStatusCode у [dbo].[AttemptStatus]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_WFPOperationAttempt_CollaborativeDeal` | Зовнішній ключ: negotiationId → negotiationId у [dbo].[CollaborativeDeal]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_WFPOperationAttempt_MerchantAccount` | Зовнішній ключ: merchantAccountId → merchantAccountId у [dbo].[MerchantAccount]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `FK_WFPOperationAttempt_OperationType` | Зовнішній ключ: operationCode → operationCode у [dbo].[PaymentOperationType]. UPDATE NO_ACTION; DELETE NO_ACTION. |
| `CK_WFPOperationAttempt_Currency` | Обмеження допустимих значень: (len(Trim([currency]))=(3)). |
| `CK_WFPOperationAttempt_OperationType` | Обмеження допустимих значень: (len(Trim([wfpOperationType]))>(0)). |
| `CK_WFPOperationAttempt_OrderReference` | Обмеження допустимих значень: (len(Trim([orderReference]))>(0)). |
| `CK_WFPOperationAttempt_RequestedAmount` | Обмеження допустимих значень: ([requestedAmount]>(0)). |
| `IX_WFPOperationAttempt_DealOperation` | Індекс NONCLUSTERED: negotiationId, operationCode, attemptStatusCode, createdAtUtc, attemptId, requestedAmount (INCLUDE), confirmedAmount (INCLUDE), currency (INCLUDE), merchantAccountId (INCLUDE), orderReference (INCLUDE), wfpTransactionStatus (INCLUDE), wfpReasonCode (INCLUDE), wfpOperationType (INCLUDE). |
| `PK_WFPOperationAttempt` | Індекс CLUSTERED UNIQUE: attemptId. |

## Представлення


### `vCollaborativeDealDetails`

Єдиний read model, один рядок на DealNegotiation, включно з Draft і Failed. До погодження умови реконструюються, після беруться з CollaborativeDeal. Компонує учасників, фізичні й платіжні факти та виводить статус, активність, фіналізацію й блокування. NULL-статус/невизначеність не означають дозвіл продовжувати або звільнити Order. Не містить секретів; процедури повторно перевіряють передумови під блокуваннями. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `authorDelivererUserId` | `bigint` | ні | Ідентифікатор автора Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `authorDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор автора Order замовника. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `latestRevisionId` | `bigint` | так | Ідентифікатор актуальної редакції для оптимістичної перевірки погодження. Backend: SELECT=1, UPDATE=0. |
| `termsRevision` | `bigint` | ні | Порядковий номер актуальної редакції; 0 якщо редакцій немає. Для погодження використовувати latestRevisionId. Backend: SELECT=1, UPDATE=0. |
| `lastProposedAtUtc` | `datetime2(7)` | так | UTC-момент останньої пропозиції умов. Backend: SELECT=1, UPDATE=0. |
| `lastProposedByUserId` | `bigint` | так | Ідентифікатор автора останньої пропозиції. Backend: SELECT=1, UPDATE=0. |
| `delivererAccepted` | `bit` | так | Ознака погодження кур'єром: автор актуальної пропозиції або вже укладена угода. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterAccepted` | `bit` | так | Ознака погодження замовником: автор актуальної пропозиції або вже укладена угода. Backend: SELECT=1, UPDATE=0. |
| `agreedAtUtc` | `datetime2(7)` | так | UTC-момент остаточного погодження умов. Backend: SELECT=1, UPDATE=0. |
| `isAgreed` | `bit` | так | Ознака наявності фізично укладеної CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | так | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | так | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithoutCommission` | `decimal(18,2)` | так | Запропонована або остаточно погоджена ціна без комісії, база винагороди кур'єра. Backend: SELECT=1, UPDATE=0. |
| `currency` | `char(3)` | ні | Трилітерний код валюти; для погодженої угоди UAH. Backend: SELECT=1, UPDATE=0. |
| `senderParticipantId` | `bigint` | так | Ідентифікатор учасника в ролі відправника. Backend: SELECT=1, UPDATE=0. |
| `receiverParticipantId` | `bigint` | так | Ідентифікатор учасника в ролі отримувача. Backend: SELECT=1, UPDATE=0. |
| `orderReference` | `nvarchar(100)` | так | Зовнішнє посилання на замовлення/фінансову операцію; для погодженої угоди генерується GUID. Backend: SELECT=1, UPDATE=0. |
| `senderParticipantStatusCode` | `varchar(64)` | так | Похідний стан учасника-відправника. Backend: SELECT=1, UPDATE=0. |
| `receiverParticipantStatusCode` | `varchar(64)` | так | Похідний стан учасника-отримувача. Backend: SELECT=1, UPDATE=0. |
| `areDeliveryParticipantsActive` | `bit` | так | Ознака наявності активних відправника та отримувача. Backend: SELECT=1, UPDATE=0. |
| `isHandoverConfirmed` | `bit` | ні | Ознака факту підтвердженої передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedByUserId` | `bigint` | так | Ідентифікатор кур'єра, який підтвердив передачу. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryConfirmed` | `bit` | ні | Ознака факту підтвердженого вручення посилки. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження вручення посилки. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedByUserId` | `bigint` | так | Ідентифікатор кур'єра, який підтвердив вручення. Backend: SELECT=1, UPDATE=0. |
| `relevantCommissionRate` | `decimal(9,6)` | так | Історична ставка комісії на interactionStartAtUtc; NULL за відсутності однозначної політики. Backend: SELECT=1, UPDATE=0. |
| `commissionAmount` | `decimal(18,2)` | так | Розрахована сума комісії за історичною ставкою. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithCommission` | `decimal(18,2)` | так | Розрахована вартість для замовника з комісією. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryRequesterPaymentMethodSelected` | `bit` | ні | Ознака актуального невимкненого методу замовника. Backend: SELECT=1, UPDATE=0. |
| `isDelivererPaymentMethodSelected` | `bit` | ні | Ознака актуального невимкненого методу кур'єра. Backend: SELECT=1, UPDATE=0. |
| `isAuthorizationSucceeded` | `bit` | ні | Ознака семантично успішного резервування коштів. Backend: SELECT=1, UPDATE=0. |
| `isSettlementSucceeded` | `bit` | ні | Ознака семантично успішного списання резерву. Backend: SELECT=1, UPDATE=0. |
| `isCourierPayoutSucceeded` | `bit` | ні | Ознака семантично успішної виплати винагороди кур'єру. Backend: SELECT=1, UPDATE=0. |
| `isAuthorizationCancellationSucceeded` | `bit` | ні | Ознака семантично успішного скасування авторизації. Backend: SELECT=1, UPDATE=0. |
| `isPaymentRefundSucceeded` | `bit` | ні | Ознака семантично успішного повернення списаних коштів. Backend: SELECT=1, UPDATE=0. |
| `isPaymentOutcomeUncertain` | `bit` | ні | Ознака фінансової невизначеності; не можна трактувати як дозвіл повторити платіж. Backend: SELECT=1, UPDATE=0. |
| `hasPaymentInconsistency` | `bit` | ні | Діагностична ознака фінансової суперечності, не самостійний доказ зовнішнього збитку. Backend: SELECT=1, UPDATE=0. |
| `nextPaymentOperationCode` | `varchar(64)` | так | Похідний наступний платіжний крок; не lease, не дозвіл на зовнішній виклик сам по собі. Backend: SELECT=1, UPDATE=0. |
| `dealExecutionStatusCode` | `varchar(64)` | так | Похідний код життєвого циклу угоди; NULL можливий за суперечливих фактів. Backend: SELECT=1, UPDATE=0. |
| `isActive` | `bit` | так | Ознака нефіналізованої угоди; невизначені активні стани консервативно не звільняють Order. Backend: SELECT=1, UPDATE=0. |
| `isFinalized` | `bit` | так | Ознака завершеного циклу за похідною моделлю. Backend: SELECT=1, UPDATE=0. |
| `cancelledAtUtc` | `datetime2(7)` | так | UTC-момент скасування; NULL до фіксації скасування. Backend: SELECT=1, UPDATE=0. |
| `cancelledByUserId` | `bigint` | так | Ідентифікатор користувача, який скасував переговори. Backend: SELECT=1, UPDATE=0. |
| `hasDealInconsistency` | `bit` | так | Діагностична ознака суперечливих фактів угоди, включно з конфліктами Order. Backend: SELECT=1, UPDATE=0. |
| `isExecutionBlocked` | `bit` | так | Ознака блокування штатного виконання через неузгодженість або невизначеність; не дозвіл на довільне врегулювання. Backend: SELECT=1, UPDATE=0. |
| `dealNumber` | `bigint` | так | Порядковий номер циклу переговорів у межах взаємодії. Backend: SELECT=1, UPDATE=0. |
| `totalDealCount` | `bigint` | так | Загальна кількість циклів переговорів у відповідному контексті/агрегаті. Backend: SELECT=1, UPDATE=0. |
| `isLatestDeal` | `bit` | так | Ознака останнього циклу переговорів у взаємодії. Backend: SELECT=1, UPDATE=0. |
| `activeDealNumber` | `bigint` | так | Номер єдиного активного циклу у взаємодії; NULL за відсутності однозначного циклу. Backend: SELECT=1, UPDATE=0. |

### `vDealDeliveryState`

Один рядок на погоджену угоду: ідентифікатори секретів, ознаки, час та виконавець підтвердження передачі/вручення. Не повертає зашифровані значення, не визначає фінансовий стан. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `finishDeliverySecretId` | `bigint` | ні | Ідентифікатор секрету підтвердження вручення. Backend: SELECT=1, UPDATE=0. |
| `startDeliverySecretId` | `bigint` | ні | Ідентифікатор секрету передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedByUserId` | `bigint` | так | Ідентифікатор кур'єра, який підтвердив передачу. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження вручення посилки. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedByUserId` | `bigint` | так | Ідентифікатор кур'єра, який підтвердив вручення. Backend: SELECT=1, UPDATE=0. |
| `isHandoverConfirmed` | `bit` | так | Ознака факту підтвердженої передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryConfirmed` | `bit` | так | Ознака факту підтвердженого вручення посилки. Backend: SELECT=1, UPDATE=0. |

### `vDealParticipantDetails`

Деталі фізичних ролей Sender/Receiver в переговорах: із поточної редакції до погодження, з CollaborativeDeal після. Розв'язує джерело, особу, контакт, активність у контексті замовника. Містить персональні дані, не публічний API. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `participantSourceCode` | `varchar(64)` | так | Код джерела учасника доставки. Backend: SELECT=1, UPDATE=0. |
| `participantRoleCode` | `varchar(64)` | так | Фізична роль Sender або Receiver. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `participantId` | `bigint` | ні | Стабільний ідентифікатор учасника доставки. Backend: SELECT=1, UPDATE=0. |
| `userId` | `bigint` | так | Ідентифікатор розв’язаної зареєстрованої особи; NULL для телефонного учасника без акаунта або нерозв’язаної ідентичності. Backend: SELECT=1, UPDATE=0. |
| `phoneNumber` | `nvarchar(32)` | так | Номер телефону, персональні дані; для підтвердження потрібна зовнішня перевірка backend. Backend: SELECT=1, UPDATE=0. |
| `firstName` | `nvarchar(200)` | так | Ім'я учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `lastName` | `nvarchar(200)` | так | Прізвище учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `trustedConnectionId` | `bigint` | так | Ідентифікатор довіреного зв'язку як джерела учасника. Backend: SELECT=1, UPDATE=0. |
| `phoneParticipantId` | `bigint` | так | Ідентифікатор факту телефонного залучення. Backend: SELECT=1, UPDATE=0. |
| `participantStatusCode` | `varchar(64)` | так | Код похідного стану учасника в межах відповідного довідника. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryRequester` | `bit` | так | Ознака того, що учасник доставки є замовником. Backend: SELECT=1, UPDATE=0. |

### `vDealPaymentReversalDetails`

Діагностика AuthorizationCancellation та PaymentRefund; зіставляє з попередньою відповідною успішною спробою, merchant, сумою, валютою та реквізитами. Логічний зв'язок, не фізичний FK; неоднозначність відображається прапорцями. Не виконує повернень. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `reversalAttemptId` | `bigint` | ні | Ідентифікатор спроби скасування резерву або повернення. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `operationCode` | `varchar(64)` | ні | Внутрішній тип фінансової операції. Backend: SELECT=1, UPDATE=0. |
| `attemptStatusCode` | `varchar(64)` | ні | Код заявленого результату звернення до платіжного провайдера; не самостійна гарантія успішності. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `responseReceivedAtUtc` | `datetime2(7)` | так | UTC-момент отримання відповіді провайдера backend. Backend: SELECT=1, UPDATE=0. |
| `merchantAccountId` | `bigint` | ні | Ідентифікатор облікового запису платіжного провайдера. Backend: SELECT=1, UPDATE=0. |
| `orderReference` | `nvarchar(100)` | ні | Зовнішнє посилання на замовлення/фінансову операцію; для погодженої угоди генерується GUID. Backend: SELECT=1, UPDATE=0. |
| `requestedAmount` | `decimal(18,2)` | ні | Сума зовнішньої платіжної операції, запитана backend. Backend: SELECT=1, UPDATE=0. |
| `confirmedAmount` | `decimal(18,2)` | так | Сума, підтверджена провайдером; NULL якщо не отримана. Backend: SELECT=1, UPDATE=0. |
| `currency` | `char(3)` | ні | Трилітерний код валюти; для погодженої угоди UAH. Backend: SELECT=1, UPDATE=0. |
| `wfpTransactionStatus` | `varchar(64)` | так | Статус транзакції, повідомлений WayForPay; інтерпретується разом з іншими реквізитами. Backend: SELECT=1, UPDATE=0. |
| `wfpReasonCode` | `int` | так | Код причини/результату WayForPay. Backend: SELECT=1, UPDATE=0. |
| `wfpReason` | `nvarchar(max)` | так | Текст причини/результату, повідомлений WayForPay. Backend: SELECT=1, UPDATE=0. |
| `originalOperationCode` | `varchar(13)` | так | Тип вихідної операції: Authorization або Settlement відповідно до повернення. Backend: SELECT=1, UPDATE=0. |
| `originalAttemptId` | `bigint` | так | Ідентифікатор однозначно знайденої вихідної спроби, не фізичний FK. Backend: SELECT=1, UPDATE=0. |
| `originalAttemptAtUtc` | `datetime2(7)` | так | UTC-момент знайденої вихідної спроби. Backend: SELECT=1, UPDATE=0. |
| `originalConfirmedAmount` | `decimal(18,2)` | так | Підтверджена сума вихідної операції. Backend: SELECT=1, UPDATE=0. |
| `originalMerchantAccountId` | `bigint` | так | Merchant вихідної операції. Backend: SELECT=1, UPDATE=0. |
| `originalAttemptCount` | `bigint` | так | Кількість кандидатів на вихідну спробу для повернення. Backend: SELECT=1, UPDATE=0. |
| `isOriginalAttemptResolved` | `bit` | так | Ознака однозначного знаходження вихідної платіжної спроби. Backend: SELECT=1, UPDATE=0. |
| `isOriginalContextConsistent` | `bit` | так | Ознака узгодженості реквізитів вихідної операції та повернення. Backend: SELECT=1, UPDATE=0. |
| `isReversalAmountConsistent` | `bit` | так | Ознака узгодженості суми повернення з вихідною операцією. Backend: SELECT=1, UPDATE=0. |
| `isAuthorizationCancellationSucceeded` | `bit` | так | Ознака семантично успішного скасування авторизації. Backend: SELECT=1, UPDATE=0. |
| `isPaymentRefundSucceeded` | `bit` | так | Ознака семантично успішного повернення списаних коштів. Backend: SELECT=1, UPDATE=0. |
| `isPaymentOutcomeUncertain` | `bit` | так | Ознака фінансової невизначеності; не можна трактувати як дозвіл повторити платіж. Backend: SELECT=1, UPDATE=0. |
| `hasPaymentInconsistency` | `bit` | так | Діагностична ознака фінансової суперечності, не самостійний доказ зовнішнього збитку. Backend: SELECT=1, UPDATE=0. |

### `vDealPaymentState`

Фінансовий read model погодженої угоди: тариф на початок InteractionContext, ціна, готовність методів, семантичний успіх операцій, невизначеність та суперечності. Наступний нормативний крок не є резервуванням зовнішнього виклику; точність реального WFP-контракту потребує інтеграційної перевірки. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithoutCommission` | `decimal(18,2)` | ні | Запропонована або остаточно погоджена ціна без комісії, база винагороди кур'єра. Backend: SELECT=1, UPDATE=0. |
| `currency` | `char(3)` | ні | Трилітерний код валюти; для погодженої угоди UAH. Backend: SELECT=1, UPDATE=0. |
| `relevantCommissionRate` | `decimal(9,6)` | так | Історична ставка комісії на interactionStartAtUtc; NULL за відсутності однозначної політики. Backend: SELECT=1, UPDATE=0. |
| `commissionAmount` | `decimal(18,2)` | так | Розрахована сума комісії за історичною ставкою. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithCommission` | `decimal(18,2)` | так | Розрахована вартість для замовника з комісією. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryRequesterPaymentMethodSelected` | `bit` | так | Ознака актуального невимкненого методу замовника. Backend: SELECT=1, UPDATE=0. |
| `isDelivererPaymentMethodSelected` | `bit` | так | Ознака актуального невимкненого методу кур'єра. Backend: SELECT=1, UPDATE=0. |
| `isAuthorizationSucceeded` | `bit` | так | Ознака семантично успішного резервування коштів. Backend: SELECT=1, UPDATE=0. |
| `isSettlementSucceeded` | `bit` | так | Ознака семантично успішного списання резерву. Backend: SELECT=1, UPDATE=0. |
| `isCourierPayoutSucceeded` | `bit` | так | Ознака семантично успішної виплати винагороди кур'єру. Backend: SELECT=1, UPDATE=0. |
| `isAuthorizationCancellationSucceeded` | `bit` | так | Ознака семантично успішного скасування авторизації. Backend: SELECT=1, UPDATE=0. |
| `isPaymentRefundSucceeded` | `bit` | так | Ознака семантично успішного повернення списаних коштів. Backend: SELECT=1, UPDATE=0. |
| `authorizedAtUtc` | `datetime2(7)` | так | UTC-момент семантично успішної авторизації. Backend: SELECT=1, UPDATE=0. |
| `settledAtUtc` | `datetime2(7)` | так | UTC-момент семантично успішного списання резерву. Backend: SELECT=1, UPDATE=0. |
| `courierPaidAtUtc` | `datetime2(7)` | так | UTC-момент семантично успішної виплати кур'єру. Backend: SELECT=1, UPDATE=0. |
| `authorizationCancelledAtUtc` | `datetime2(7)` | так | UTC-момент семантично успішного скасування резерву. Backend: SELECT=1, UPDATE=0. |
| `paymentRefundedAtUtc` | `datetime2(7)` | так | UTC-момент семантично успішного повернення коштів. Backend: SELECT=1, UPDATE=0. |
| `lastAttemptId` | `bigint` | так | Ідентифікатор останньої зареєстрованої спроби. Backend: SELECT=1, UPDATE=0. |
| `lastOperationCode` | `varchar(64)` | так | Тип останньої зареєстрованої платіжної операції. Backend: SELECT=1, UPDATE=0. |
| `lastAttemptStatusCode` | `varchar(64)` | так | Заявлений статус останньої спроби. Backend: SELECT=1, UPDATE=0. |
| `lastAttemptAtUtc` | `datetime2(7)` | так | UTC-момент останньої зареєстрованої спроби. Backend: SELECT=1, UPDATE=0. |
| `isPaymentOutcomeUncertain` | `bit` | так | Ознака фінансової невизначеності; не можна трактувати як дозвіл повторити платіж. Backend: SELECT=1, UPDATE=0. |
| `hasPaymentInconsistency` | `bit` | так | Діагностична ознака фінансової суперечності, не самостійний доказ зовнішнього збитку. Backend: SELECT=1, UPDATE=0. |
| `nextPaymentOperationCode` | `varchar(64)` | так | Похідний наступний платіжний крок; не lease, не дозвіл на зовнішній виклик сам по собі. Backend: SELECT=1, UPDATE=0. |

### `vDealPhoneParticipantDetails`

Інтерпретує телефонне залучення: cancelledAtUtc → Rejected, confirmedAtUtc → Active, інакше Pending. Виводить дані запрошеної особи, не перевіряє зовнішній OTP. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `phoneParticipantId` | `bigint` | ні | Ідентифікатор факту телефонного залучення. IDENTITY(None,None). Backend: SELECT=1, UPDATE=0. |
| `phoneNumber` | `nvarchar(32)` | ні | Номер телефону, персональні дані; для підтвердження потрібна зовнішня перевірка backend. Backend: SELECT=1, UPDATE=0. |
| `firstName` | `nvarchar(200)` | так | Ім'я учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `lastName` | `nvarchar(200)` | так | Прізвище учасника з відповідного джерела ідентичності. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `confirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження відповідного факту; NULL до підтвердження. Backend: SELECT=1, UPDATE=0. |
| `cancelledAtUtc` | `datetime2(7)` | так | UTC-момент скасування; NULL до фіксації скасування. Backend: SELECT=1, UPDATE=0. |
| `requestedByUserId` | `bigint` | ні | Ідентифікатор замовника, що ініціював телефонне залучення. Backend: SELECT=1, UPDATE=0. |
| `participantStatusCode` | `varchar(64)` | так | Код похідного стану учасника в межах відповідного довідника. Backend: SELECT=1, UPDATE=0. |

### `vDealRepeatedPaymentOperations`

Діагностика груп із кількома заявленими Succeeded для однієї угоди й типу операції; кількість, часи та сума підтверджених значень. Не доводить, що провайдер реально списав кошти кілька разів. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `operationCode` | `varchar(64)` | ні | Внутрішній тип фінансової операції. Backend: SELECT=1, UPDATE=0. |
| `reportedSuccessCount` | `bigint` | так | Кількість спроб, заявлених як Succeeded, не підтверджена кількість реальних списань. Backend: SELECT=1, UPDATE=0. |
| `firstAttemptAtUtc` | `datetime2(7)` | так | UTC-момент першої спроби у групі. Backend: SELECT=1, UPDATE=0. |
| `lastAttemptAtUtc` | `datetime2(7)` | так | UTC-момент останньої зареєстрованої спроби. Backend: SELECT=1, UPDATE=0. |
| `totalReportedConfirmedAmount` | `decimal(38,2)` | так | Сума підтверджених значень спроб, заявлених як Succeeded; діагностична, не бухгалтерський баланс. Backend: SELECT=1, UPDATE=0. |

### `vDealReviewEligibility`

Кандидати на відгук між основними сторонами погодженої угоди; canCreateReview враховує Fulfilled, фіналізацію, відсутність блокування виконання, неблокований акаунт автора та відсутність попереднього відгуку. Процедура повторює перевірки під блокуваннями. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `dealExecutionStatusCode` | `varchar(64)` | так | Похідний код життєвого циклу угоди; NULL можливий за суперечливих фактів. Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. Backend: SELECT=1, UPDATE=0. |
| `authorRoleCode` | `varchar(17)` | ні | Роль автора в контексті даного запису. Backend: SELECT=1, UPDATE=0. |
| `targetUserId` | `bigint` | ні | Ідентифікатор адресата відгуку. Backend: SELECT=1, UPDATE=0. |
| `targetRoleCode` | `varchar(17)` | ні | Роль адресата відгуку. Backend: SELECT=1, UPDATE=0. |
| `reviewId` | `bigint` | так | Ідентифікатор відгуку. Backend: SELECT=1, UPDATE=0. |
| `hasReview` | `bit` | так | Ознака вже створеного відгуку конкретної сторони цієї угоди. Backend: SELECT=1, UPDATE=0. |
| `canCreateReview` | `bit` | так | Похідна можливість залишити відгук; запис потребує повторної транзакційної перевірки. Backend: SELECT=1, UPDATE=0. |

### `vDealRevisionDetails`

Один рядок на редакцію. Відновлює останнє значення кожного з п'яти полів на момент редакції; нумерує за createdAtUtc, revisionId. Перетворює ціну/ID у типи та WKT у geography SRID 4326. Не є механізмом валідації довільного запису в таблиці. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `revisionId` | `bigint` | ні | Ідентифікатор редакції умов. Backend: SELECT=1, UPDATE=0. |
| `revisionNumber` | `bigint` | так | Порядковий номер редакції у циклі переговорів. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. Backend: SELECT=1, UPDATE=0. |
| `isLatestRevision` | `bit` | так | Ознака останньої редакції цього циклу. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | так | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | так | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `finalPriceWithoutCommission` | `decimal(18,2)` | так | Запропонована або остаточно погоджена ціна без комісії, база винагороди кур'єра. Backend: SELECT=1, UPDATE=0. |
| `senderParticipantId` | `bigint` | так | Ідентифікатор учасника в ролі відправника. Backend: SELECT=1, UPDATE=0. |
| `receiverParticipantId` | `bigint` | так | Ідентифікатор учасника в ролі отримувача. Backend: SELECT=1, UPDATE=0. |

### `vDealSelectedPaymentMethod`

Історія виборів методів основними сторонами. isPaymentActive=1 лише для останнього вибору конкретного користувача, якщо метод не вимкнений. Виводить масковані реквізити без токенів. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionParticipantRoleCode` | `varchar(64)` | так | Роль у взаємодії: Deliverer, DeliveryRequester або ThirdParty. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `choicedPaymentMethodId` | `bigint` | ні | Ідентифікатор факту вибору методу; розв'язує однакові часові позначки. Backend: SELECT=1, UPDATE=0. |
| `selectedAtUtc` | `datetime2(7)` | ні | UTC-момент фіксації вибору платіжного методу. Backend: SELECT=1, UPDATE=0. |
| `paymentMethodId` | `bigint` | ні | Ідентифікатор платіжного методу користувача. Backend: SELECT=1, UPDATE=0. |
| `maskedCardNumber` | `varchar(32)` | ні | Маскований номер картки, не повний PAN. Backend: SELECT=1, UPDATE=0. |
| `cardType` | `varchar(40)` | ні | Тип картки, отриманий із платіжних реквізитів. Backend: SELECT=1, UPDATE=0. |
| `isPaymentActive` | `bit` | так | Ознака останнього вибору користувача в угоді за умови невимкненого методу. Backend: SELECT=1, UPDATE=0. |

### `vDelivererIntentDetails`

Деталі Order кур'єра, агрегати взаємодій та угод, остання/активна угода, доступність як ініціатора/цілі. Published потрібний для цілі; Private або Published для ініціатора; активні та виконані угоди обмежують доступність. Не замінює перевірку профілю. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `authorDelivererUserId` | `bigint` | ні | Ідентифікатор автора Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `startingCoordinates` | `geography` | ні | Початкова точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `endCoordinates` | `geography` | ні | Кінцева точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `availableMaxWeight` | `decimal(12,3)` | так | Максимальна вага посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxLength` | `decimal(12,3)` | так | Максимальна довжина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxDepth` | `decimal(12,3)` | так | Максимальна глибина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxHeight` | `decimal(12,3)` | так | Максимальна висота посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `minRewardReceived` | `decimal(18,2)` | так | Нижня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxRewardReceived` | `decimal(18,2)` | так | Верхня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `departureTimeAtUtc` | `datetime2(7)` | ні | Запланований UTC-момент відправлення кур'єра. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `totalInteractionCount` | `bigint` | так | Загальна кількість взаємодій у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `unilateralInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Unilateral. Backend: SELECT=1, UPDATE=0. |
| `mutualInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Mutual. Backend: SELECT=1, UPDATE=0. |
| `rejectedInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Rejected. Backend: SELECT=1, UPDATE=0. |
| `totalDealCount` | `bigint` | так | Загальна кількість циклів переговорів у відповідному контексті/агрегаті. Backend: SELECT=1, UPDATE=0. |
| `activeDealCount` | `bigint` | так | Кількість угод з isActive=1, включно з невизначеними активними станами. Backend: SELECT=1, UPDATE=0. |
| `fulfilledDealCount` | `bigint` | так | Кількість угод у стані Fulfilled. Backend: SELECT=1, UPDATE=0. |
| `lastDealId` | `bigint` | так | Ідентифікатор останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `lastDealExecutionStatusCode` | `varchar(64)` | так | Похідний статус останнього циклу. Backend: SELECT=1, UPDATE=0. |
| `lastDealCreatedAtUtc` | `datetime2(7)` | так | UTC-момент створення останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `activeDealId` | `bigint` | так | Ідентифікатор переговорів активної угоди, якщо її визначено. Backend: SELECT=1, UPDATE=0. |
| `activeDealExecutionStatusCode` | `varchar(64)` | так | Похідний стан активної угоди, якщо її визначено. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsTarget` | `bit` | так | Похідна доступність Order як цілі; не резервує Order. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsInitiator` | `bit` | так | Похідна доступність Order як ініціатора; не замінює перевірку профілю/автора. Backend: SELECT=1, UPDATE=0. |

### `vDelivererPublicOrderDetails`

Опубліковані доступні цільові Order кур'єра з доступним профілем автора, рейтингом і кількістю виконаних угод. Не містить контактів/секретів; доступність не є резервуванням Order. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `authorDelivererUserId` | `bigint` | ні | Ідентифікатор автора Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `authorRoleCode` | `varchar(64)` | так | Роль автора в контексті даного запису. Backend: SELECT=1, UPDATE=0. |
| `givenName` | `nvarchar(200)` | так | Ім'я з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `familyName` | `nvarchar(200)` | так | Прізвище з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `isVerified` | `bit` | так | Ознака останньої успішної перевірки з чинним терміном дії; не перевірка блокування сама по собі. Backend: SELECT=1, UPDATE=0. |
| `authorRegisteredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації, повернений із профілю автора. Backend: SELECT=1, UPDATE=0. |
| `averageRating` | `decimal(4,2)` | так | Середня оцінка відгуків для відповідної ролі; NULL за відсутності оцінок. Backend: SELECT=1, UPDATE=0. |
| `reviewCount` | `bigint` | ні | Кількість відгуків у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `hasRating` | `bit` | ні | Ознака існування відгуків для ролі. Backend: SELECT=1, UPDATE=0. |
| `authorFulfilledDealCount` | `bigint` | так | Кількість успішно виконаних угод автора у відповідній ролі. Backend: SELECT=1, UPDATE=0. |
| `startingCoordinates` | `geography` | ні | Початкова точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `endCoordinates` | `geography` | ні | Кінцева точка маршруту кур'єра, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `departureTimeAtUtc` | `datetime2(7)` | ні | Запланований UTC-момент відправлення кур'єра. Backend: SELECT=1, UPDATE=0. |
| `availableMaxWeight` | `decimal(12,3)` | так | Максимальна вага посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxLength` | `decimal(12,3)` | так | Максимальна довжина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxDepth` | `decimal(12,3)` | так | Максимальна глибина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `availableMaxHeight` | `decimal(12,3)` | так | Максимальна висота посилки, яку готовий перевозити кур'єр; NULL — межу не задано. Backend: SELECT=1, UPDATE=0. |
| `minRewardReceived` | `decimal(18,2)` | так | Нижня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxRewardReceived` | `decimal(18,2)` | так | Верхня межа бажаної винагороди кур'єра, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsTarget` | `bit` | так | Похідна доступність Order як цілі; не резервує Order. Backend: SELECT=1, UPDATE=0. |

### `vDeliveryRequesterIntentDetails`

Деталі Order замовника з посилкою, агрегатами взаємодій та угод, останньою/активною угодою й доступністю. Публічність не дорівнює доступності; профіль перевіряється окремо. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `authorDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор автора Order замовника. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | ні | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | ні | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `minPriceWithoutCommission` | `decimal(18,2)` | так | Нижня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxPriceWithoutCommission` | `decimal(18,2)` | так | Верхня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `validFrom` | `datetime2(7)` | ні | Початок системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `validTo` | `datetime2(7)` | ні | Виключна верхня межа системного UTC-інтервалу чинності версії. Backend: SELECT=1, UPDATE=0. |
| `shipmentName` | `nvarchar(200)` | ні | Назва посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDescription` | `nvarchar(2000)` | так | Необов'язковий текстовий опис посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentWeight` | `decimal(12,3)` | ні | Додатна вага посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentLength` | `decimal(12,3)` | ні | Додатна довжина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDepth` | `decimal(12,3)` | ні | Додатна глибина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentHeight` | `decimal(12,3)` | ні | Додатна висота посилки. Backend: SELECT=1, UPDATE=0. |
| `totalInteractionCount` | `bigint` | так | Загальна кількість взаємодій у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `unilateralInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Unilateral. Backend: SELECT=1, UPDATE=0. |
| `mutualInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Mutual. Backend: SELECT=1, UPDATE=0. |
| `rejectedInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Rejected. Backend: SELECT=1, UPDATE=0. |
| `totalDealCount` | `bigint` | так | Загальна кількість циклів переговорів у відповідному контексті/агрегаті. Backend: SELECT=1, UPDATE=0. |
| `activeDealCount` | `bigint` | так | Кількість угод з isActive=1, включно з невизначеними активними станами. Backend: SELECT=1, UPDATE=0. |
| `fulfilledDealCount` | `bigint` | так | Кількість угод у стані Fulfilled. Backend: SELECT=1, UPDATE=0. |
| `lastDealId` | `bigint` | так | Ідентифікатор останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `lastDealExecutionStatusCode` | `varchar(64)` | так | Похідний статус останнього циклу. Backend: SELECT=1, UPDATE=0. |
| `lastDealCreatedAtUtc` | `datetime2(7)` | так | UTC-момент створення останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `activeDealId` | `bigint` | так | Ідентифікатор переговорів активної угоди, якщо її визначено. Backend: SELECT=1, UPDATE=0. |
| `activeDealExecutionStatusCode` | `varchar(64)` | так | Похідний стан активної угоди, якщо її визначено. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsTarget` | `bit` | так | Похідна доступність Order як цілі; не резервує Order. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsInitiator` | `bit` | так | Похідна доступність Order як ініціатора; не замінює перевірку профілю/автора. Backend: SELECT=1, UPDATE=0. |

### `vDeliveryRequesterPublicOrderDetails`

Публічні доступні цільові Order замовника з описом посилки, профілем автора, рейтингом та кількістю виконаних угод. Не є резервуванням чи авторизацією. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `authorDeliveryRequesterUserId` | `bigint` | ні | Ідентифікатор автора Order замовника. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `authorRoleCode` | `varchar(64)` | так | Роль автора в контексті даного запису. Backend: SELECT=1, UPDATE=0. |
| `givenName` | `nvarchar(200)` | так | Ім'я з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `familyName` | `nvarchar(200)` | так | Прізвище з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `isVerified` | `bit` | так | Ознака останньої успішної перевірки з чинним терміном дії; не перевірка блокування сама по собі. Backend: SELECT=1, UPDATE=0. |
| `authorRegisteredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації, повернений із профілю автора. Backend: SELECT=1, UPDATE=0. |
| `averageRating` | `decimal(4,2)` | так | Середня оцінка відгуків для відповідної ролі; NULL за відсутності оцінок. Backend: SELECT=1, UPDATE=0. |
| `reviewCount` | `bigint` | ні | Кількість відгуків у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `hasRating` | `bit` | ні | Ознака існування відгуків для ролі. Backend: SELECT=1, UPDATE=0. |
| `authorFulfilledDealCount` | `bigint` | так | Кількість успішно виконаних угод автора у відповідній ролі. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | ні | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | ні | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterShipmentId` | `bigint` | ні | Ідентифікатор посилки замовника. Backend: SELECT=1, UPDATE=0. |
| `shipmentName` | `nvarchar(200)` | ні | Назва посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDescription` | `nvarchar(2000)` | так | Необов'язковий текстовий опис посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentWeight` | `decimal(12,3)` | ні | Додатна вага посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentLength` | `decimal(12,3)` | ні | Додатна довжина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentDepth` | `decimal(12,3)` | ні | Додатна глибина посилки. Backend: SELECT=1, UPDATE=0. |
| `shipmentHeight` | `decimal(12,3)` | ні | Додатна висота посилки. Backend: SELECT=1, UPDATE=0. |
| `minPriceWithoutCommission` | `decimal(18,2)` | так | Нижня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `maxPriceWithoutCommission` | `decimal(18,2)` | так | Верхня межа ціни без комісії, NULL — не задана. Backend: SELECT=1, UPDATE=0. |
| `isAvailableAsTarget` | `bit` | так | Похідна доступність Order як цілі; не резервує Order. Backend: SELECT=1, UPDATE=0. |

### `vInteractionContextDetails`

Контекст, історична політика поточного статусу на початок взаємодії, загальний лічильник повідомлень і похідна архівність при Fulfilled в іншому контексті зі спільним Order. canSendMessage не перевіряє конкретного автора. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `interactionStartAtUtc` | `datetime2(7)` | ні | UTC-момент створення взаємодії; використовується для вибору історичних політик. Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `requestInitiatorCode` | `varchar(64)` | ні | Роль ініціатора взаємодії. Backend: SELECT=1, UPDATE=0. |
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. Backend: SELECT=1, UPDATE=0. |
| `maxNumberMessages` | `int` | так | Загальний числовий ліміт повідомлень; NULL — без числового ліміту. Backend: SELECT=1, UPDATE=0. |
| `policyStatusDescription` | `nvarchar(500)` | так | Пояснення політики чату для статусу взаємодії. Backend: SELECT=1, UPDATE=0. |
| `policyValidFrom` | `datetime2(7)` | так | Початок UTC-інтервалу історичної політики чату. Backend: SELECT=1, UPDATE=0. |
| `policyValidTo` | `datetime2(7)` | так | Виключна верхня межа UTC-інтервалу історичної політики чату. Backend: SELECT=1, UPDATE=0. |
| `messageCount` | `bigint` | так | Загальна кількість повідомлень контексту. Backend: SELECT=1, UPDATE=0. |
| `isArchived` | `bit` | так | Ознака архівності через Fulfilled в іншій взаємодії зі спільним Order. Backend: SELECT=1, UPDATE=0. |
| `canSendMessage` | `bit` | так | Загальна можливість надсилання за політикою/архівністю; не авторизація конкретного автора. Backend: SELECT=1, UPDATE=0. |

### `vInteractionParticipant`

Read model належності особи до взаємодії: основні автори Order навіть без переговорів, треті особи за призначенням кожного циклу переговорів, включно з історичними; для поточного доступу фільтрувати цикл і статус. Не тотожний фізичним ролям; userId може бути NULL у телефонної особи. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | так | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `userId` | `bigint` | так | Ідентифікатор зареєстрованого учасника взаємодії; NULL можливий для телефонної особи. Backend: SELECT=1, UPDATE=0. |
| `participantId` | `bigint` | так | Стабільний ідентифікатор учасника доставки. Backend: SELECT=1, UPDATE=0. |
| `participantRoleCode` | `varchar(64)` | так | Фізична роль Sender або Receiver. Backend: SELECT=1, UPDATE=0. |
| `participantStatusCode` | `varchar(64)` | так | Код похідного стану учасника в межах відповідного довідника. Backend: SELECT=1, UPDATE=0. |
| `phoneParticipantId` | `bigint` | так | Ідентифікатор факту телефонного залучення. Backend: SELECT=1, UPDATE=0. |
| `interactionParticipantRoleCode` | `varchar(64)` | так | Роль у взаємодії: Deliverer, DeliveryRequester або ThirdParty. Backend: SELECT=1, UPDATE=0. |

### `vTrustedConnectionDetails`

Один рядок на запит довіри; поєднує факти відхилення, створення й припинення у Pending/Rejected/Active/Terminated. Містить контактні дані, потребує фільтрації за авторизованою особою. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `connectionCode` | `varchar(64)` | так | Код стану довіреного зв'язку. Backend: SELECT=1, UPDATE=0. |
| `requestId` | `bigint` | ні | Ідентифікатор запиту відповідної підсистеми. Backend: SELECT=1, UPDATE=0. |
| `connectionId` | `bigint` | так | Ідентифікатор довіреного зв'язку, рівний causedRequestId. Backend: SELECT=1, UPDATE=0. |
| `connectionCreatedAtUtc` | `datetime2(7)` | так | UTC-момент прийняття запиту й створення зв'язку. Backend: SELECT=1, UPDATE=0. |
| `terminatedAtUtc` | `datetime2(7)` | так | UTC-момент припинення довіреного зв'язку; NULL для неприпиненого. Backend: SELECT=1, UPDATE=0. |
| `terminatedByUserId` | `bigint` | так | Ідентифікатор сторони, яка припинила довірений зв'язок. Backend: SELECT=1, UPDATE=0. |
| `requestSendedAtUtc` | `datetime2(7)` | ні | UTC-момент надсилання запиту довіри (історична назва поля). Backend: SELECT=1, UPDATE=0. |
| `rejectedByUserId` | `bigint` | так | Ідентифікатор сторони, яка відхилила запит довіри; NULL до відхилення. Backend: SELECT=1, UPDATE=0. |
| `initiatorUserId` | `bigint` | ні | Ідентифікатор відправника запиту довіри. Backend: SELECT=1, UPDATE=0. |
| `receiverUserId` | `bigint` | ні | Ідентифікатор отримувача запиту довіри. Backend: SELECT=1, UPDATE=0. |
| `receiverPhoneNumber` | `nvarchar(32)` | так | Номер телефону отримувача запиту довіри; персональні дані. Backend: SELECT=1, UPDATE=0. |

### `vUserActivityStatistics`

Агрегати активності основних сторін за ролями та All, унікальні контрагенти, стани угод, підтверджені події, частка Fulfilled серед Fulfilled+Failed. Популярна роль за кількістю взаємодій; нічия не вибирає роль довільно. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `totalInteractionCount` | `bigint` | ні | Загальна кількість взаємодій у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `unilateralInteractionCount` | `bigint` | ні | Кількість взаємодій зі статусом Unilateral. Backend: SELECT=1, UPDATE=0. |
| `mutualInteractionCount` | `bigint` | ні | Кількість взаємодій зі статусом Mutual. Backend: SELECT=1, UPDATE=0. |
| `rejectedInteractionCount` | `bigint` | ні | Кількість взаємодій зі статусом Rejected. Backend: SELECT=1, UPDATE=0. |
| `uniqueCounterpartyCount` | `bigint` | ні | Кількість різних основних контрагентів за взаємодіями. Backend: SELECT=1, UPDATE=0. |
| `uniqueMutualCounterpartyCount` | `bigint` | ні | Кількість різних основних контрагентів за Mutual-взаємодіями. Backend: SELECT=1, UPDATE=0. |
| `totalDealCount` | `bigint` | ні | Загальна кількість циклів переговорів у відповідному контексті/агрегаті. Backend: SELECT=1, UPDATE=0. |
| `agreedDealCount` | `bigint` | ні | Кількість циклів із фактом укладання угоди. Backend: SELECT=1, UPDATE=0. |
| `activeDealCount` | `bigint` | ні | Кількість угод з isActive=1, включно з невизначеними активними станами. Backend: SELECT=1, UPDATE=0. |
| `draftDealCount` | `bigint` | ні | Кількість циклів у стані Draft. Backend: SELECT=1, UPDATE=0. |
| `fulfilledDealCount` | `bigint` | ні | Кількість угод у стані Fulfilled. Backend: SELECT=1, UPDATE=0. |
| `failedDealCount` | `bigint` | ні | Кількість циклів у стані Failed. Backend: SELECT=1, UPDATE=0. |
| `undefinedDealCount` | `bigint` | ні | Кількість угод із невизначеним похідним статусом. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedCount` | `bigint` | ні | Кількість угод із підтвердженою передачею кур'єру. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedCount` | `bigint` | ні | Кількість угод із підтвердженим врученням. Backend: SELECT=1, UPDATE=0. |
| `dealSuccessRatePercent` | `decimal(5,2)` | так | Частка успішно виконаних угод серед Fulfilled+Failed у відсотках; NULL без фіналізованих циклів. Backend: SELECT=1, UPDATE=0. |
| `delivererInteractionCount` | `bigint` | ні | Кількість взаємодій користувача у ролі Deliverer. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterInteractionCount` | `bigint` | ні | Кількість взаємодій користувача у ролі DeliveryRequester. Backend: SELECT=1, UPDATE=0. |
| `mostPopularRoleCode` | `varchar(17)` | так | Роль із більшою кількістю взаємодій; NULL за нічиєї або поза агрегатом All. Backend: SELECT=1, UPDATE=0. |
| `isRolePopularityTied` | `bit` | так | Ознака однакової ненульової кількості взаємодій двох ролей у агрегаті All. Backend: SELECT=1, UPDATE=0. |

### `vUserDealActivity`

Предметні факти угоди в проєкції основного користувача та його ролі: контрагент, стани, фізичні події й координати. Основа статистики та географії, не окремий журнал. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `counterpartyUserId` | `bigint` | ні | Ідентифікатор іншої основної сторони взаємодії/угоди. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `agreedAtUtc` | `datetime2(7)` | так | UTC-момент остаточного погодження умов. Backend: SELECT=1, UPDATE=0. |
| `cancelledAtUtc` | `datetime2(7)` | так | UTC-момент скасування; NULL до фіксації скасування. Backend: SELECT=1, UPDATE=0. |
| `dealExecutionStatusCode` | `varchar(64)` | так | Похідний код життєвого циклу угоди; NULL можливий за суперечливих фактів. Backend: SELECT=1, UPDATE=0. |
| `isAgreed` | `bit` | так | Ознака наявності фізично укладеної CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `isActive` | `bit` | так | Похідна активність угоди з vCollaborativeDealDetails. Backend: SELECT=1, UPDATE=0. |
| `isFinalized` | `bit` | так | Ознака завершеного циклу за похідною моделлю. Backend: SELECT=1, UPDATE=0. |
| `isHandoverConfirmed` | `bit` | ні | Ознака факту підтвердженої передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `handoverConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження передачі посилки кур'єру. Backend: SELECT=1, UPDATE=0. |
| `isDeliveryConfirmed` | `bit` | ні | Ознака факту підтвердженого вручення посилки. Backend: SELECT=1, UPDATE=0. |
| `deliveryConfirmedAtUtc` | `datetime2(7)` | так | UTC-момент підтвердження вручення посилки. Backend: SELECT=1, UPDATE=0. |
| `receivingCoordinates` | `geography` | так | Координати передачі посилки кур'єру, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `destinationCoordinates` | `geography` | так | Координати вручення посилки, geography Point/SRID 4326. Backend: SELECT=1, UPDATE=0. |
| `hasDealInconsistency` | `bit` | так | Діагностична ознака суперечливих фактів угоди, включно з конфліктами Order. Backend: SELECT=1, UPDATE=0. |
| `hasPaymentInconsistency` | `bit` | ні | Діагностична ознака фінансової суперечності, не самостійний доказ зовнішнього збитку. Backend: SELECT=1, UPDATE=0. |
| `isExecutionBlocked` | `bit` | так | Ознака блокування штатного виконання через неузгодженість або невизначеність; не дозвіл на довільне врегулювання. Backend: SELECT=1, UPDATE=0. |

### `vUserGeographicActivity`

Підтверджені точки передачі й вручення за ролями та All, координати округлено до двох десяткових знаків, кількість точок і distinct угод. Не GPS-трек і не точні межі фізичної території. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `latitude` | `decimal(9,2)` | так | Широта центру комірки, округлена до 0.01 градуса. Backend: SELECT=1, UPDATE=0. |
| `longitude` | `decimal(9,2)` | так | Довгота центру комірки, округлена до 0.01 градуса. Backend: SELECT=1, UPDATE=0. |
| `cellCenterCoordinates` | `geography` | так | Географічна точка з округлених координат комірки, не фактичний GPS-трек. Backend: SELECT=1, UPDATE=0. |
| `activityPointCount` | `bigint` | так | Кількість підтверджених фізичних точок у географічній комірці. Backend: SELECT=1, UPDATE=0. |
| `distinctDealCount` | `bigint` | так | Кількість різних negotiationId у відповідній географічній комірці. Backend: SELECT=1, UPDATE=0. |
| `activityRank` | `bigint` | так | Ранг географічної комірки за активністю в межах користувача/ролі. Backend: SELECT=1, UPDATE=0. |

### `vUserInteractionActivity`

Проєкція кожної взаємодії на її основних учасників, роль і контрагента; джерело агрегатів, а не фізичні факти доставки. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `counterpartyUserId` | `bigint` | ні | Ідентифікатор іншої основної сторони взаємодії/угоди. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `interactionStartAtUtc` | `datetime2(7)` | ні | UTC-момент створення взаємодії; використовується для вибору історичних політик. Backend: SELECT=1, UPDATE=0. |
| `interactionStatusCode` | `varchar(64)` | ні | Код стану взаємодії: Unilateral, Mutual, Rejected. Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | ні | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | ні | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |

### `vUserOrderHistory`

Історія скасованих або остаточно використаних Order основних ролей; Fulfilled має пріоритет у похідному статусі. Прапорець суперечностей не приховує проблемні записи. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `orderId` | `bigint` | ні | Ідентифікатор Order у відповідній ролі; без roleCode не глобально унікальний. Backend: SELECT=1, UPDATE=0. |
| `delivererIntentId` | `bigint` | так | Ідентифікатор Order кур'єра. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterIntentId` | `bigint` | так | Ідентифікатор Order замовника. Backend: SELECT=1, UPDATE=0. |
| `deliveryRequesterShipmentId` | `bigint` | так | Ідентифікатор посилки замовника. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `orderStatusCode` | `varchar(64)` | ні | Фізичний статус публікації Order, не гарантія доступності чи виконання. Backend: SELECT=1, UPDATE=0. |
| `orderHistoryStatusCode` | `varchar(9)` | так | Похідний статус історії Order: Fulfilled має пріоритет над Cancelled. Backend: SELECT=1, UPDATE=0. |
| `isFulfilled` | `bit` | так | Ознака наявності виконаної угоди для Order. Backend: SELECT=1, UPDATE=0. |
| `isCancelled` | `bit` | так | Ознака фізичного статусу Order Cancelled. Backend: SELECT=1, UPDATE=0. |
| `totalInteractionCount` | `bigint` | так | Загальна кількість взаємодій у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `unilateralInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Unilateral. Backend: SELECT=1, UPDATE=0. |
| `mutualInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Mutual. Backend: SELECT=1, UPDATE=0. |
| `rejectedInteractionCount` | `bigint` | так | Кількість взаємодій зі статусом Rejected. Backend: SELECT=1, UPDATE=0. |
| `totalDealCount` | `bigint` | так | Загальна кількість циклів переговорів у відповідному контексті/агрегаті. Backend: SELECT=1, UPDATE=0. |
| `activeDealCount` | `bigint` | так | Кількість угод з isActive=1, включно з невизначеними активними станами. Backend: SELECT=1, UPDATE=0. |
| `fulfilledDealCount` | `bigint` | так | Кількість угод у стані Fulfilled. Backend: SELECT=1, UPDATE=0. |
| `lastDealId` | `bigint` | так | Ідентифікатор останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `lastDealExecutionStatusCode` | `varchar(64)` | так | Похідний статус останнього циклу. Backend: SELECT=1, UPDATE=0. |
| `lastDealCreatedAtUtc` | `datetime2(7)` | так | UTC-момент створення останнього циклу переговорів. Backend: SELECT=1, UPDATE=0. |
| `hasOrderHistoryInconsistency` | `bit` | так | Діагностика суперечностей історії Order (наприклад, кілька Fulfilled або активна угода у фінальному Order). Backend: SELECT=1, UPDATE=0. |

### `vUserPaymentMethodDetails`

Безпечніша для читання проєкція методів: масковані реквізити, час створення/вимкнення й локальна активність; без recToken/rec2Token. Не перевіряє чинність у провайдера. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `paymentMethodId` | `bigint` | ні | Ідентифікатор платіжного методу користувача. IDENTITY(None,None). Backend: SELECT=1, UPDATE=0. |
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `maskedCardNumber` | `varchar(32)` | ні | Маскований номер картки, не повний PAN. Backend: SELECT=1, UPDATE=0. |
| `cardType` | `varchar(40)` | ні | Тип картки, отриманий із платіжних реквізитів. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |
| `disabledAtUtc` | `datetime2(7)` | так | UTC-момент вимкнення платіжного методу; NULL означає локально активний метод. Backend: SELECT=1, UPDATE=0. |
| `isActive` | `bit` | так | Ознака disabledAtUtc IS NULL; не підтверджує доступність у WFP. Backend: SELECT=1, UPDATE=0. |

### `vUserPublicProfile`

Профіль за наявною роллю, доступність враховує верифікацію, блокування акаунта й ролі. Імена лише для верифікованої особи, рейтинг за роллю; не повертає телефон чи email. Фільтрувати isAvailable для публічних сценаріїв. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `givenName` | `nvarchar(200)` | так | Ім'я з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `familyName` | `nvarchar(200)` | так | Прізвище з даних документа; публічний профіль повертає лише за актуальної верифікації. Backend: SELECT=1, UPDATE=0. |
| `isVerified` | `bit` | так | Ознака останньої успішної перевірки з чинним терміном дії; не перевірка блокування сама по собі. Backend: SELECT=1, UPDATE=0. |
| `registeredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації UserAccount. Backend: SELECT=1, UPDATE=0. |
| `roleRegisteredAtUtc` | `datetime2(7)` | ні | UTC-момент реєстрації відповідної ролі. Backend: SELECT=1, UPDATE=0. |
| `averageRating` | `decimal(4,2)` | так | Середня оцінка відгуків для відповідної ролі; NULL за відсутності оцінок. Backend: SELECT=1, UPDATE=0. |
| `reviewCount` | `bigint` | ні | Кількість відгуків у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `hasRating` | `bit` | ні | Ознака існування відгуків для ролі. Backend: SELECT=1, UPDATE=0. |
| `isAccountBlocked` | `bit` | ні | Ознака блокування UserAccount. Backend: SELECT=1, UPDATE=0. |
| `isRoleBlocked` | `bit` | ні | Ознака блокування відповідної ролі окремо від акаунта. Backend: SELECT=1, UPDATE=0. |
| `isAvailable` | `bit` | так | Ознака доступності профілю: активний акаунт і роль, чинна верифікація. Backend: SELECT=1, UPDATE=0. |

### `vUserReviewDetails`

Деталі відгуків з ролями автора та адресата, визначеними через контекст угоди. Не змінює фізичний відгук. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `reviewId` | `bigint` | ні | Ідентифікатор відгуку. Backend: SELECT=1, UPDATE=0. |
| `negotiationId` | `bigint` | ні | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. Backend: SELECT=1, UPDATE=0. |
| `interactionContextId` | `bigint` | ні | Ідентифікатор контексту взаємодії двох Order. Backend: SELECT=1, UPDATE=0. |
| `authorUserId` | `bigint` | ні | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. Backend: SELECT=1, UPDATE=0. |
| `authorRoleCode` | `varchar(17)` | так | Роль автора в контексті даного запису. Backend: SELECT=1, UPDATE=0. |
| `targetUserId` | `bigint` | ні | Ідентифікатор адресата відгуку. Backend: SELECT=1, UPDATE=0. |
| `targetRoleCode` | `varchar(17)` | так | Роль адресата відгуку. Backend: SELECT=1, UPDATE=0. |
| `rating` | `tinyint` | ні | Оцінка від 1 до 5. Backend: SELECT=1, UPDATE=0. |
| `comment` | `nvarchar(2000)` | так | Необов'язковий текст відгуку. Backend: SELECT=1, UPDATE=0. |
| `createdAtUtc` | `datetime2(7)` | ні | UTC-момент створення відповідного запису або предметного факту. Backend: SELECT=1, UPDATE=0. |

### `vUserRoleRating`

Агрегований рейтинг за користувачем і роллю; кількість, середня оцінка, останній відгук і hasRating. Відсутність оцінок не є нульовою оцінкою. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `roleCode` | `varchar(64)` | так | Код ролі користувача в проєкції; у статистиці All означає сукупність ролей. Backend: SELECT=1, UPDATE=0. |
| `averageRating` | `decimal(4,2)` | так | Середня оцінка відгуків для відповідної ролі; NULL за відсутності оцінок. Backend: SELECT=1, UPDATE=0. |
| `reviewCount` | `bigint` | ні | Кількість відгуків у відповідному агрегаті. Backend: SELECT=1, UPDATE=0. |
| `lastReviewAtUtc` | `datetime2(7)` | так | UTC-момент останнього відгуку в агрегаті. Backend: SELECT=1, UPDATE=0. |
| `hasRating` | `bit` | так | Ознака існування відгуків для ролі. Backend: SELECT=1, UPDATE=0. |

### `vUserVerificationStatus`

Останній результат верифікації серед усіх документів користувача за checkedAtUtc, verificationId. Succeeded із майбутнім validUntilUtc означає isVerified=1; пізніший неуспіх скасовує актуальність, прострочений успіх → Expired, відсутність → NotVerified. Не враховує блокування акаунта самостійно. Ефективні права passby_backend (Postflight): SELECT=1, INSERT=0, UPDATE=0, DELETE=0.

| Поле | Тип | NULL | Опис |
|---|---|---|---|
| `userId` | `bigint` | ні | Ідентифікатор користувача відповідно до контексту рядка. Backend: SELECT=1, UPDATE=0. |
| `verificationId` | `bigint` | так | Ідентифікатор факту перевірки особи. Backend: SELECT=1, UPDATE=0. |
| `documentId` | `bigint` | так | Ідентифікатор валідованого документа. Backend: SELECT=1, UPDATE=0. |
| `lastVerificationCode` | `varchar(64)` | так | Результат останньої перевірки, незалежно від її поточної чинності. Backend: SELECT=1, UPDATE=0. |
| `lastVerificationAtUtc` | `datetime2(7)` | так | UTC-момент останньої перевірки особи. Backend: SELECT=1, UPDATE=0. |
| `validUntilUtc` | `datetime2(7)` | так | UTC-момент завершення чинності успішної верифікації; NULL для невдалого результату. Backend: SELECT=1, UPDATE=0. |
| `isVerified` | `bit` | так | Ознака останньої успішної перевірки з чинним терміном дії; не перевірка блокування сама по собі. Backend: SELECT=1, UPDATE=0. |
| `verificationStatusCode` | `varchar(64)` | так | Похідний стан перевірки: останній результат або NotVerified/Expired. Backend: SELECT=1, UPDATE=0. |

## Збережені процедури


### `AcceptCollaborativeDeal`

Атомарне укладання останнього активного Draft у Mutual: основна сторона, не автор останньої пропозиції, точний ExpectedRevisionId, повні умови, активні різні учасники, доступні Order. Блокує обидва Order, створює два різні зашифровані секрети й CollaborativeDeal. Повертає vCollaborativeDealDetails у AwaitingPaymentMethodSelection. Backend генерує та шифрує секрети. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51442, 51443, 51444, 51445, 51446, 51447, 51448, 52203, 52204, 51449, 51450, 51454, 51453, 51451, 51452, 52205, 52206, 52207, 52208, 52209, 52210, 52211.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@ExpectedRevisionId` | `bigint` | Обов’язковий додатний ID останньої редакції, яку погоджує інша сторона. |
| `@PickupConfirmationTokenEncrypted` | `varbinary(max)` | Непорожній зашифрований секрет передачі, відмінний від секрету вручення; генерує backend. |
| `@DeliveryConfirmationTokenEncrypted` | `varbinary(max)` | Непорожній зашифрований секрет вручення, відмінний від секрету передачі; генерує backend. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51442 | Invalid agreement parameters. |
| 51443 | Both encrypted confirmation tokens are required. |
| 51444 | Encrypted confirmation tokens must be different. |
| 51445 | Negotiation not found. |
| 51446 | Interaction must be Mutual. |
| 51447 | Invalid interaction parties. |
| 51448 | Actor does not participate in the interaction. |
| 52203 | Intents are not eligible for agreement. |
| 52204 | Both negotiating parties must be active. |
| 51449 | Negotiation is unavailable. |
| 51450 | Only the latest active draft can be accepted. |
| 51454 | At least one intent has a conflicting deal. |
| 51453 | Expected revision is outdated. |
| 51451 | Invalid proposal author. |
| 51452 | A user cannot accept their own proposal. |
| 52205 | Deal terms are incomplete. |
| 52206 | Invalid final deal price. |
| 52207 | Sender and receiver must be different participants. |
| 52208 | Invalid agreed coordinates. |
| 52209 | Sender must be an active delivery participant. |
| 52210 | Receiver must be an active delivery participant. |
| 52211 | The agreed deal is inconsistent. |

### `AcceptInteractionContext`

Автор цільового Order приймає Unilateral → Mutual. Оновлення з перевіркою поточного стану; повторне прийняття відхиляється. Повертає ID та статус. ResponderUserId передає довірений backend. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51040, 51041.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@ResponderUserId` | `bigint` | ID автентифікованого автора цільового Order. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51040 | InteractionContextId and ResponderUserId are required. |
| 51041 | Interaction cannot be accepted: invalid state or responder. |

### `AcquireInteractionIntentLocks`

Внутрішній helper: вимагає активної транзакції; exclusive transaction-owned sp_getapplock для двох Order у стабільному порядку, потім UPDLOCK/HOLDLOCK і повторна перевірка зв'язків. Повертає ID та стан через OUTPUT. Не викликати без зовнішньої транзакції. Ефективні права passby_backend (Postflight): EXECUTE=0. Коди власних помилок: 51100, 51101, 51102, 51103, 51104.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@DelivererIntentId` | `bigint OUTPUT` | Ідентифікатор Order кур'єра. OUTPUT: повертає значення з заблокованого контексту. |
| `@DeliveryRequesterIntentId` | `bigint OUTPUT` | Ідентифікатор Order замовника. OUTPUT: повертає значення з заблокованого контексту. |
| `@RequestInitiatorCode` | `varchar(64) OUTPUT` | Роль ініціатора взаємодії. OUTPUT: повертає значення з заблокованого контексту. |
| `@InteractionStatusCode` | `varchar(64) OUTPUT` | Код стану взаємодії: Unilateral, Mutual, Rejected. OUTPUT: повертає значення з заблокованого контексту. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51100 | Active transaction required. |
| 51101 | InteractionContext not found. |
| 51102 | First intent lock failed. |
| 51103 | Second intent lock failed. |
| 51104 | InteractionContext changed. |

### `AcquireTrustedConnectionPairLock`

Внутрішній helper: активна транзакція, дві різні особи, exclusive transaction-owned applock за впорядкованою парою ID. Серіалізує зміни довіри незалежно від напрямку запиту. Ефективні права passby_backend (Postflight): EXECUTE=0. Коди власних помилок: 52803, 52804, 52805.

| Параметр | Тип | Опис |
|---|---|---|
| `@FirstUserId` | `bigint` | ID першого користувача в парі довіреного зв'язку. |
| `@SecondUserId` | `bigint` | ID другого користувача в парі довіреного зв'язку. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52803 | An active transaction is required. |
| 52804 | Invalid user pair. |
| 52805 | Failed to lock trusted connection pair. |

### `AssertTrustedConnectionUsersEligible`

Внутрішня перевірка двох активних верифікованих акаунтів за останньою перевіркою особи. HOLDLOCK, помилка за невідповідності; не створює зв'язок. Ефективні права passby_backend (Postflight): EXECUTE=0. Коди власних помилок: 52806.

| Параметр | Тип | Опис |
|---|---|---|
| `@FirstUserId` | `bigint` | ID першого користувача в парі довіреного зв'язку. |
| `@SecondUserId` | `bigint` | ID другого користувача в парі довіреного зв'язку. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52806 | Both users must have active verified accounts. |

### `CloseInteractionContext`

Основна сторона атомарно закриває Unilateral/Mutual → Rejected. Повтор Rejected ідемпотентний; активна або Fulfilled угода блокує закриття, Failed не заважає. Не змінює Order. Повертає попередній/новий статус і wasChanged. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51634, 51635, 51636, 51637, 51638, 51639.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51634 | Invalid interaction closure parameters. |
| 51635 | Linked Orders not found. |
| 51636 | Actor does not participate in this interaction. |
| 51637 | Invalid interaction state. |
| 51638 | Interaction has an active or fulfilled deal. |
| 51639 | Interaction closure failed. |

### `CompleteCollaborativeDeal`

Сумісний read-only контракт: CollaborativeDealId фактично negotiationId. Підтверджує лише вже узгоджений Fulfilled із завершеними фізичними/фінансовими фактами, без блокування чи невизначеності. Не змінює статус і не здійснює платіж. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52515, 52516.

| Параметр | Тип | Опис |
|---|---|---|
| `@CollaborativeDealId` | `bigint` | Історична назва параметра: передавати negotiationId, не окремий ID CollaborativeDeal. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52515 | Deal identifier is required. |
| 52516 | Deal has not been successfully fulfilled. |

### `ConfirmDealDeliveryStage`

Внутрішній атомарний механізм Handover/Delivery: активний кур'єр у Mutual, правильний стан, авторизація, відсутність суперечностей, точне порівняння зашифрованого секрету та одноразова фіксація часу/автора. Handover → InTransit, Delivery → AwaitingPayout. Backend перевіряє QR; повторне підтвердження не дозволено. Ефективні права passby_backend (Postflight): EXECUTE=0. Коди власних помилок: 52305, 52306, 52307, 52308, 52309, 52310, 52311, 52312, 52313.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@StageCode` | `varchar(16)` | Handover або Delivery; визначає потрібний секрет і передумови етапу. |
| `@VerifiedTokenEncrypted` | `varbinary(max)` | Зашифроване значення секрету, який backend уже отримав і перевірив; SQL звіряє точні байти. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52305 | Invalid confirmation parameters. |
| 52306 | Negotiation not found. |
| 52307 | Interaction must be Mutual. |
| 52308 | Only the active courier may confirm delivery. |
| 52309 | Agreed deal not found. |
| 52310 | Invalid deal state for delivery confirmation. |
| 52311 | Invalid physical delivery sequence. |
| 52312 | Invalid, changed or already confirmed secret. |
| 52313 | Resulting deal state is inconsistent. |

### `ConfirmDealDelivery`

Публічний SQL-контракт для фіксації вручення: wrapper ConfirmDealDeliveryStage зі StageCode=Delivery; вимагає InTransit та коректний секрет, повертає факт і AwaitingPayout. Не проводить фінансові операції. Ефективні права passby_backend (Postflight): EXECUTE=1.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@VerifiedTokenEncrypted` | `varbinary(max)` | Зашифроване значення секрету, який backend уже отримав і перевірив; SQL звіряє точні байти. |

### `ConfirmDealHandover`

Публічний SQL-контракт для фіксації передачі кур'єру: wrapper ConfirmDealDeliveryStage зі StageCode=Handover; вимагає AwaitingHandover та коректний секрет, повертає факт і InTransit. Ефективні права passby_backend (Postflight): EXECUTE=1.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@VerifiedTokenEncrypted` | `varbinary(max)` | Зашифроване значення секрету, який backend уже отримав і перевірив; SQL звіряє точні байти. |

### `ConfirmUserPhoneNumber`

Фіксує перевірений backend номер активного акаунта у форматі E.164 (2..15 цифр після +, перша ненульова). Унікальність підтверджених номерів через індекс; точний повтор зберігає початковий час. Повертає ID, номер і час. Не надсилає SMS і не перевіряє OTP. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52703, 52704, 52705.

| Параметр | Тип | Опис |
|---|---|---|
| `@UserId` | `bigint` | Ідентифікатор користувача відповідно до контексту рядка. |
| `@PhoneNumber` | `nvarchar(4000)` | Номер телефону, персональні дані; для підтвердження потрібна зовнішня перевірка backend. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52703 | Invalid user identifier or phone number format. |
| 52704 | User account is unavailable. |
| 52705 | Phone number already belongs to another account. |

### `CreateDealParticipant`

Замовник у Mutual створює джерело учасника: сам замовник, активний належний довірений зв'язок або інший телефон. Перевіряє поточні угоди, бере блокування Order; повертає participantId і стан Active/Pending. Не призначає Sender/Receiver автоматично: це робить пропозиція умов. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52903, 52904, 52905, 52906, 52907, 52908, 52909, 52910, 52911, 52912.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@ParticipantSourceCode` | `varchar(64)` | Код джерела учасника доставки. |
| `@TrustedConnectionId` | `bigint` | Ідентифікатор довіреного зв'язку як джерела учасника. За замовчуванням: NULL. |
| `@PhoneNumber` | `nvarchar(4000)` | Номер телефону, персональні дані; для підтвердження потрібна зовнішня перевірка backend. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52903 | Invalid participant parameters. |
| 52904 | Invalid participant source parameters. |
| 52905 | Interaction must be Mutual. |
| 52906 | Only the delivery requester may select participants. |
| 52907 | Requester account is unavailable. |
| 52908 | Delivery participants cannot be selected in the current state. |
| 52909 | Trusted connection is unavailable or unrelated to requester. |
| 52910 | Trusted participant account is unavailable. |
| 52911 | Invalid phone number format. |
| 52912 | Requester cannot invite their own phone number. |

### `CreateDelivererOrder`

Створює Order кур'єра, перевіряє координати та час; застосовує Draft або політику Manual/Automatic. Повертає ID і статус. Автор передається із довіреної автентифікації; процедура не замінює прикладну перевірку доступу до ролі. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51010, 51011, 51012.

| Параметр | Тип | Опис |
|---|---|---|
| `@AuthorDelivererUserId` | `bigint` | Ідентифікатор автора Order кур'єра. |
| `@StartLatitude` | `float` | Широта початку маршруту, −90..90. |
| `@StartLongitude` | `float` | Довгота початку маршруту, −180..180. |
| `@EndLatitude` | `float` | Широта кінцевої точки кур'єра, −90..90. |
| `@EndLongitude` | `float` | Довгота кінцевої точки кур'єра, −180..180. |
| `@DepartureTimeAtUtc` | `datetime2(7)` | Запланований UTC-момент відправлення кур'єра. |
| `@AvailableMaxWeight` | `decimal(12,3)` | Максимальна вага посилки, яку готовий перевозити кур'єр; NULL — межу не задано. За замовчуванням: NULL. |
| `@AvailableMaxLength` | `decimal(12,3)` | Максимальна довжина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. За замовчуванням: NULL. |
| `@AvailableMaxDepth` | `decimal(12,3)` | Максимальна глибина посилки, яку готовий перевозити кур'єр; NULL — межу не задано. За замовчуванням: NULL. |
| `@AvailableMaxHeight` | `decimal(12,3)` | Максимальна висота посилки, яку готовий перевозити кур'єр; NULL — межу не задано. За замовчуванням: NULL. |
| `@MinRewardReceived` | `decimal(18,2)` | Нижня межа бажаної винагороди кур'єра, NULL — не задана. За замовчуванням: NULL. |
| `@MaxRewardReceived` | `decimal(18,2)` | Верхня межа бажаної винагороди кур'єра, NULL — не задана. За замовчуванням: NULL. |
| `@SaveAsDraft` | `bit` | 1 створити Draft незалежно від політики; 0 застосувати Manual/Automatic. За замовчуванням: 0. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51010 | SaveAsDraft cannot be NULL. |
| 51011 | Invalid coordinates. |
| 51012 | Departure time is required. |

### `CreateDeliveryRequesterOrder`

Створює Order замовника з власною посилкою; перевіряє координати, власність гарантує складений FK. Draft має пріоритет над політикою. Повертає ID і статус; автор із довіреного контексту. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51013, 51014.

| Параметр | Тип | Опис |
|---|---|---|
| `@AuthorDeliveryRequesterUserId` | `bigint` | Ідентифікатор автора Order замовника. |
| `@DeliveryRequesterShipmentId` | `bigint` | Ідентифікатор посилки замовника. |
| `@ReceivingLatitude` | `float` | Широта точки отримання кур'єром, −90..90. |
| `@ReceivingLongitude` | `float` | Довгота точки отримання кур'єром, −180..180. |
| `@DestinationLatitude` | `float` | Широта точки вручення, −90..90. |
| `@DestinationLongitude` | `float` | Довгота точки вручення, −180..180. |
| `@MinPriceWithoutCommission` | `decimal(18,2)` | Нижня межа ціни без комісії, NULL — не задана. За замовчуванням: NULL. |
| `@MaxPriceWithoutCommission` | `decimal(18,2)` | Верхня межа ціни без комісії, NULL — не задана. За замовчуванням: NULL. |
| `@SaveAsDraft` | `bit` | 1 створити Draft незалежно від політики; 0 застосувати Manual/Automatic. За замовчуванням: 0. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51013 | SaveAsDraft cannot be NULL. |
| 51014 | Invalid coordinates. |

### `CreateIdentityVerification`

Реєструє факт перевірки власного документа активного акаунта. Валідує код, час, чинність успіху, requestId. Точний повтор повертає наявний факт, відмінний вміст того ж requestId → 53607. Власна транзакція або savepoint. Backend здійснює зовнішню перевірку й передає достовірний результат. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 53601, 53602, 53603, 53604, 53605, 53606, 53607.

| Параметр | Тип | Опис |
|---|---|---|
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@DocumentId` | `bigint` | Ідентифікатор валідованого документа. |
| `@VerificationCode` | `varchar(64)` | Код результату перевірки особи з VerificationOutcome. |
| `@CheckedAtUtc` | `datetime2(7)` | UTC-момент виконання перевірки особи, переданий довіреним backend. |
| `@ValidUntilUtc` | `datetime2(7)` | UTC-момент завершення чинності успішної верифікації; NULL для невдалого результату. |
| `@RequestId` | `uniqueidentifier` | UUID ідемпотентного запиту у межах документа; точний повтор повертає той самий факт. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 53601 | Invalid verification parameters. |
| 53602 | Unknown verification outcome. |
| 53603 | Invalid verification timestamp. |
| 53604 | Invalid successful verification validity. |
| 53604 | Failed verification cannot have a validity period. |
| 53605 | User account is unavailable. |
| 53606 | Document is unavailable or belongs to another user. |
| 53607 | Verification request already exists with different data. |

### `CreateInteractionContext`

Створює Unilateral між власним доступним Order ініціатора та опублікованим доступним Order іншої сторони; перевіряє верифікацію/доступність обох профілів, забороняє самовзаємодію, блокує D/R. Повертає ID контексту, Order та статус. Не гарантує унікальність пари Order. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51020, 51021, 51030, 51031, 51023, 51024, 51025, 51026, 51028, 51029, 51032, 51033, 51035.

| Параметр | Тип | Опис |
|---|---|---|
| `@RequestInitiatorCode` | `varchar(64)` | Роль ініціатора взаємодії. |
| `@InitiatorUserId` | `bigint` | ID автентифікованого ініціатора взаємодії. |
| `@TargetOrderId` | `bigint` | ID Order протилежної ролі, ціль взаємодії. |
| `@InitiatorOrderId` | `bigint` | ID власного Order ініціатора відповідно до InitiatorRoleCode/RequestInitiatorCode. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51020 | Invalid initiator role. |
| 51021 | Initiator and both Orders are required. |
| 51030 | Failed to lock Order. |
| 51031 | Failed to lock second Order. |
| 51023 | Target Order is not published. |
| 51024 | Target Order is unavailable. |
| 51025 | Invalid initiator Order. |
| 51026 | Initiator Order is unavailable. |
| 51028 | Target Order is not published. |
| 51029 | Target Order is unavailable. |
| 51032 | Invalid initiator Order. |
| 51033 | Initiator Order is unavailable. |
| 51035 | Self-interaction is not allowed. |

### `CreatePaymentOperationAttempt`

Записує результат зовнішнього звернення WayForPay для погодженої угоди; валідує параметри й існування довідникових сутностей, повертає запис та фінансову діагностику. Не відкидає всі семантично суперечливі факти: вони потрібні для виявлення проблем. Не викликає провайдера, не гарантує exactly-once чи повне reconciliation. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52422, 52423, 52424, 52425, 52426, 52427.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@OperationCode` | `varchar(64)` | Внутрішній тип фінансової операції. |
| `@MerchantAccountId` | `bigint` | Ідентифікатор облікового запису платіжного провайдера. |
| `@WfpOperationType` | `varchar(64)` | Тип зовнішньої операції WayForPay, відмінний від внутрішнього operationCode. |
| `@RequestedAmount` | `decimal(18,2)` | Сума зовнішньої платіжної операції, запитана backend. |
| `@Currency` | `char(3)` | Трилітерний код валюти; для погодженої угоди UAH. |
| `@OrderReference` | `nvarchar(100)` | Зовнішнє посилання на замовлення/фінансову операцію; для погодженої угоди генерується GUID. |
| `@AttemptStatusCode` | `varchar(64)` | Код заявленого результату звернення до платіжного провайдера; не самостійна гарантія успішності. |
| `@ConfirmedAmount` | `decimal(18,2)` | Сума, підтверджена провайдером; NULL якщо не отримана. За замовчуванням: NULL. |
| `@WfpTransactionStatus` | `varchar(64)` | Статус транзакції, повідомлений WayForPay; інтерпретується разом з іншими реквізитами. За замовчуванням: NULL. |
| `@WfpReasonCode` | `int` | Код причини/результату WayForPay. За замовчуванням: NULL. |
| `@WfpReason` | `nvarchar(max)` | Текст причини/результату, повідомлений WayForPay. За замовчуванням: NULL. |
| `@WfpAuthCode` | `varchar(64)` | Код авторизації, повідомлений WayForPay; чутливий зовнішній реквізит. За замовчуванням: NULL. |
| `@WfpProcessingDateUtc` | `datetime2(7)` | UTC-момент обробки за даними провайдера. За замовчуванням: NULL. |
| `@ResponseReceivedAtUtc` | `datetime2(7)` | UTC-момент отримання відповіді провайдера backend. За замовчуванням: NULL. |
| `@WfpFee` | `decimal(18,2)` | Комісія провайдера з відповіді WFP, не ставка PricingPolicy. За замовчуванням: NULL. |
| `@MaskedCardNumber` | `varchar(32)` | Маскований номер картки, не повний PAN. За замовчуванням: NULL. |
| `@CardType` | `varchar(40)` | Тип картки, отриманий із платіжних реквізитів. За замовчуванням: NULL. |
| `@PaymentSystem` | `varchar(64)` | Платіжна система, повідомлена провайдером. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52422 | Invalid payment attempt parameters. |
| 52423 | Negotiation not found. |
| 52424 | Payment attempts require an agreed deal. |
| 52425 | Unknown payment operation type. |
| 52426 | Unknown attempt status. |
| 52427 | Merchant account not found. |

### `CreateReviewToUser`

Створює відгук основної сторони іншій основній стороні за виконаною узгодженою угодою. Перевіряє eligibility, оцінку 1..5 та коментар, захищає від дубля. Повертає створений відгук; не оновлює матеріалізований рейтинг. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 53003, 53004, 53005, 53006, 53007, 53008, 53009, 53010.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@Rating` | `int` | Оцінка від 1 до 5. |
| `@Comment` | `nvarchar(max)` | Необов'язковий текст відгуку. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 53003 | Invalid review parameters. |
| 53004 | Rating must be between 1 and 5. |
| 53005 | Review comment is too long. |
| 53006 | Negotiation not found. |
| 53007 | Author account is unavailable. |
| 53008 | Author has already reviewed this deal. |
| 53009 | Author is not eligible to review this deal. |
| 53010 | Duplicate review is not allowed. |

### `CreateTrustedConnectionRequest`

Створює запит довіри між різними активними верифікованими користувачами, серіалізує пару й перевіряє відсутність відкритого/активного зв'язку в обох напрямках. Не створює сам TrustedConnection до прийняття. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52807.

| Параметр | Тип | Опис |
|---|---|---|
| `@SenderUserId` | `bigint` | Ідентифікатор відправника запиту довіри. |
| `@ReceiverUserId` | `bigint` | Ідентифікатор отримувача запиту довіри. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52807 | Pending request or active connection already exists. |

### `FailCollaborativeDeal`

Скасовує актуальний активний цикл до початку фізичної доставки, в Mutual, основною активною стороною; CollaborativeDealId означає negotiationId. За успішної авторизації потрібне коректне скасування резерву; невизначеність блокує. Фіксує час і автора скасування, звільняє Order, не закриває InteractionContext. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52503, 52504, 52505, 52506, 52507, 52508, 52509, 52510, 52511, 52512, 52513, 52514.

| Параметр | Тип | Опис |
|---|---|---|
| `@CollaborativeDealId` | `bigint` | Історична назва параметра: передавати negotiationId, не окремий ID CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52503 | Invalid cancellation parameters. |
| 52504 | Negotiation not found. |
| 52505 | Interaction must be Mutual. |
| 52506 | Linked intents not found. |
| 52507 | Actor does not participate in the negotiation. |
| 52508 | Actor account is unavailable. |
| 52509 | Negotiation is unavailable or already cancelled. |
| 52510 | Current deal state does not allow cancellation. |
| 52511 | Payment authorization must be cancelled first. |
| 52512 | Deal execution is blocked by inconsistent facts. |
| 52513 | Negotiation cancellation failed. |
| 52514 | Resulting cancellation state is inconsistent. |

### `FindUserByConfirmedPhoneNumber`

Пошук іншого користувача за точним підтвердженим номером; перевіряє параметри та доступність відповідних акаунтів. Не використовувати як публічний довідник телефонів; авторизація та захист від масового перебору на backend. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52706, 52707.

| Параметр | Тип | Опис |
|---|---|---|
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@PhoneNumber` | `nvarchar(4000)` | Номер телефону, персональні дані; для підтвердження потрібна зовнішня перевірка backend. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52706 | Invalid search parameters. |
| 52707 | Actor account is unavailable. |

### `GetDealDeliverySecretForVerification`

Спеціалізоване читання зашифрованого секрету Handover/Delivery для активного кур'єра, пов'язаної угоди й належного етапу. Backend дешифрує/перевіряє QR і передає підтверджене зашифроване значення в ConfirmDealHandover/Delivery. Не записує факт підтвердження. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52303, 52304.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@StageCode` | `varchar(16)` | Handover або Delivery; визначає потрібний секрет і передумови етапу. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52303 | Invalid parameters. |
| 52304 | Delivery secret is unavailable. |

### `GetNextDealPaymentOperation`

Визначає допустимий наступний платіжний крок, merchant, суму, валюту та потрібні реквізити; окремий режим скасування авторизації до handover. Перевіряє стан і фінансові факти. Повернутий контракт є знімком, не lease/резервуванням виклику; backend забезпечує серіалізацію, ідемпотентність та звіряння з WFP. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52409, 52410, 52411, 52412, 52413, 52414, 52415, 52416, 52417, 52418, 52419, 52420, 52421.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@MerchantAccountId` | `bigint` | Ідентифікатор облікового запису платіжного провайдера. |
| `@CancelAuthorization` | `bit` | 1 запит на скасування резерву, 0 штатний наступний крок. За замовчуванням: 0. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52409 | Invalid payment operation parameters. |
| 52410 | Negotiation not found. |
| 52411 | Interaction must be Mutual. |
| 52412 | Deal is not available for payment execution. |
| 52413 | Authorization cannot be cancelled. |
| 52414 | No available payment operation. |
| 52415 | Payment authorization is not available. |
| 52416 | Settlement is not available. |
| 52417 | Courier payout is not available. |
| 52418 | Unsupported payment operation. |
| 52419 | Merchant account not found. |
| 52420 | Payment operation requires the original authorization merchant. |
| 52421 | Invalid financial terms. |

### `GetUserTrustedConnections`

Читання запитів/довірених зв'язків конкретного користувача з необов'язковим фільтром стану; результат орієнтований щодо цього користувача. Backend має передавати ID автентифікованої особи. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52824, 52825, 52826.

| Параметр | Тип | Опис |
|---|---|---|
| `@UserId` | `bigint` | ID автентифікованого користувача, відносно якого повертаються зв’язки. |
| `@ConnectionCode` | `varchar(64)` | Код стану довіреного зв'язку. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52824 | User identifier is required. |
| 52825 | Unknown connection status. |
| 52826 | User account is unavailable. |

### `ProposeDealRevision`

Атомарно створює переговори/нову редакцію в Mutual для основної сторони; JSON-об'єкт змін п'яти дозволених полів, перевірки типів, ролі, дублів, відсутності конфліктної угоди й актуальності ExpectedRevisionId. Відхиляє порожню або незмінну пропозицію; учасники можуть бути Active/Pending до погодження. Повертає реконструйовану редакцію; не укладає угоду. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52103, 52104, 52105, 52106, 52107, 52108, 52109, 52110, 52111, 52112, 52113, 52114, 52115, 52116, 52117, 52118, 52127, 52119, 52120, 52121, 52122, 52123, 52124, 52125, 52126.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@ChangesJson` | `nvarchar(max)` | JSON-об’єкт часткових змін: PriceWithoutCommission, receivingCoordinates, destinationCoordinates, Sender, Receiver. Координати WKT POINT (довгота широта), учасники participantId; Sender/Receiver лише замовник. Без дублів, NULL, порожніх/незмінних значень. |
| `@ExpectedRevisionId` | `bigint` | ID актуальної редакції для перевірки конкурентної зміни; NULL для створення нового циклу/першої пропозиції за контрактом ProposeDealRevision. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52103 | Invalid proposal parameters. |
| 52104 | Proposal must contain at least one change. |
| 52105 | Invalid field value or field format. |
| 52106 | Duplicate fields in proposal. |
| 52107 | Interaction must be Mutual. |
| 52108 | Linked intents not found. |
| 52109 | Actor does not participate in the interaction. |
| 52110 | Intents are not eligible for negotiation. |
| 52111 | Unknown or non-editable deal field. |
| 52112 | Actor cannot propose changes to this field. |
| 52113 | Field validation is not implemented. |
| 52114 | Invalid deal price. |
| 52115 | Invalid participant identifier. |
| 52116 | Invalid receiving coordinates. |
| 52117 | Invalid destination coordinates. |
| 52118 | Multiple active negotiations detected. |
| 52127 | Only the latest deal may be active. |
| 52119 | At least one intent is reserved or fulfilled. |
| 52120 | Expected negotiation is no longer active. |
| 52121 | Negotiation cannot be revised. |
| 52122 | Expected revision is outdated. |
| 52123 | Proposal does not change current terms. |
| 52124 | Sender and receiver must be different participants. |
| 52125 | Invalid or unavailable delivery participant. |
| 52126 | Created revision is inconsistent. |

### `RejectInteractionContext`

Відхилення Unilateral автором цільового Order; поточний стан і responder перевіряються в UPDATE. Повертає ID та статус. Для закриття взаємодії основною стороною існує CloseInteractionContext. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51042, 51043.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@ResponderUserId` | `bigint` | ID автентифікованого автора цільового Order. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51042 | InteractionContextId and ResponderUserId are required. |
| 51043 | Interaction cannot be rejected: invalid state or responder. |

### `RespondDealPhoneParticipant`

Фіксує прийняття/відмову телефонної особи після зовнішньої перевірки номера; звіряє номер із запрошенням, стан Pending, при прийнятті потребує імені/прізвища. Не перевіряє Telegram/SMS самостійно. Повертає результат участі. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52913, 52914, 52915, 52916, 52917, 52918.

| Параметр | Тип | Опис |
|---|---|---|
| `@PhoneParticipantId` | `bigint` | Ідентифікатор факту телефонного залучення. |
| `@VerifiedPhoneNumber` | `nvarchar(4000)` | Номер, зовнішньо перевірений backend для телефонного запрошення; має збігатися з запрошеним. |
| `@Accept` | `bit` | 1 прийняття, 0 відмова; допустима сторона визначається процедурою. |
| `@FirstName` | `nvarchar(4000)` | Ім'я учасника з відповідного джерела ідентичності. За замовчуванням: NULL. |
| `@LastName` | `nvarchar(4000)` | Прізвище учасника з відповідного джерела ідентичності. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52913 | Invalid participant response parameters. |
| 52914 | Invalid verified phone number. |
| 52915 | Valid first and last names are required. |
| 52916 | Phone invitation is unavailable or already processed. |
| 52917 | Participant confirmation failed. |
| 52918 | Participant rejection failed. |

### `RespondTrustedConnectionRequest`

Під блокуванням пари приймає запит отримувачем (створює TrustedConnection) або відхиляє уповноваженою стороною. Перевіряє поточний стан, при прийнятті активність/верифікацію. Зберігає історію запиту. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52808, 52809, 52810, 52811, 52812, 52813, 52814, 52815.

| Параметр | Тип | Опис |
|---|---|---|
| `@RequestId` | `bigint` | ID запиту довіри, на який відповідає сторона. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@Accept` | `bit` | 1 прийняття, 0 відмова; допустима сторона визначається процедурою. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52808 | Invalid response parameters. |
| 52809 | Trusted connection request not found. |
| 52810 | Actor is not a request participant. |
| 52811 | Only the receiver may accept the request. |
| 52812 | Actor account is unavailable. |
| 52813 | Request is no longer pending. |
| 52814 | Active trusted connection already exists. |
| 52815 | Request rejection failed. |

### `SearchCompatibleOrders`

Read-only пошук протилежної ролі для власного доступного Order верифікованого користувача. Фільтри місткості, перетину цін, часу відправлення, географії; ціль опублікована й доступна, самовзаємодію виключено. Оцінка detour=max(AB+BC+CD−AD,0) за geography.STDistance, не дорожній маршрут. Результат не резервує Order. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 53503, 53504, 53505, 53506, 53507, 53508, 53509.

| Параметр | Тип | Опис |
|---|---|---|
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@InitiatorRoleCode` | `varchar(64)` | Роль ініціатора: Deliverer або DeliveryRequester. |
| `@InitiatorOrderId` | `bigint` | ID власного Order ініціатора відповідно до InitiatorRoleCode/RequestInitiatorCode. |
| `@UseWeight` | `bit` | 1 застосувати фільтр ваги, 0 не застосовувати. За замовчуванням: 1. |
| `@UseLength` | `bit` | 1 застосувати фільтр довжини, 0 не застосовувати. За замовчуванням: 1. |
| `@UseDepth` | `bit` | 1 застосувати фільтр глибини, 0 не застосовувати. За замовчуванням: 1. |
| `@UseHeight` | `bit` | 1 застосувати фільтр висоти, 0 не застосовувати. За замовчуванням: 1. |
| `@UsePrice` | `bit` | 1 застосувати фільтр перетину цінових діапазонів, 0 не застосовувати. За замовчуванням: 1. |
| `@UseGeography` | `bit` | 1 застосувати фільтр додаткової геодезичної відстані, 0 не застосовувати. За замовчуванням: 1. |
| `@MaxExtraDistanceMeters` | `float` | Максимальна додаткова геодезична відстань у метрах, за замовчуванням 25000; застосовується за UseGeography=1. За замовчуванням: 25000. |
| `@DepartureFromUtc` | `datetime2(7)` | Нижня межа UTC-часу відправлення кур'єра; NULL без нижньої межі. За замовчуванням: NULL. |
| `@DepartureToUtc` | `datetime2(7)` | Верхня межа UTC-часу відправлення кур'єра; NULL без верхньої межі. За замовчуванням: NULL. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 53503 | Invalid search parameters. |
| 53504 | Search flags cannot be NULL. |
| 53505 | Invalid maximum extra distance. |
| 53506 | Invalid departure time interval. |
| 53507 | Initiator account or role is unavailable. |
| 53508 | Deliverer order is unavailable. |
| 53509 | Requester order is unavailable. |

### `SelectDealPaymentMethod`

Атомарний вибір власного невимкненого методу основною стороною погодженої угоди до авторизації. Зберігає історію, повтор актуального вибору ідемпотентний. Не підтверджує зовнішню чинність картки. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52403, 52404, 52405, 52406, 52407, 52408.

| Параметр | Тип | Опис |
|---|---|---|
| `@NegotiationId` | `bigint` | Ідентифікатор циклу переговорів; також PK погодженої CollaborativeDeal. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@PaymentMethodId` | `bigint` | Ідентифікатор платіжного методу користувача. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52403 | Invalid payment method selection parameters. |
| 52404 | Negotiation not found. |
| 52405 | Interaction must be Mutual. |
| 52406 | Payment method selection is not allowed. |
| 52407 | User account is unavailable. |
| 52408 | Payment method is unavailable or belongs to another user. |

### `SendUserMessage`

Запис повідомлення після перевірки контексту, автора, політики чату та архівності. Unilateral дозволяє ініціатору обмежену кількість; третя особа допускається за актуальним погодженим призначенням і активністю. Повертає факт повідомлення. Не замінює автентифікацію backend. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51040, 51041, 51042, 51045, 51043, 51044.

| Параметр | Тип | Опис |
|---|---|---|
| `@InteractionContextId` | `bigint` | Ідентифікатор контексту взаємодії двох Order. |
| `@AuthorUserId` | `bigint` | Ідентифікатор автора дії, пропозиції, повідомлення або відгуку. |
| `@MessageText` | `nvarchar(max)` | Текст повідомлення, який має відповідати перевіркам процедури. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51040 | Invalid message parameters. |
| 51041 | Interaction context not found. |
| 51042 | User is not a participant of this chat. |
| 51045 | Cannot send messages to an archived interaction. |
| 51043 | Chat access policy not found. |
| 51044 | Chat message limit exceeded. |

### `SetDelivererOrderStatus`

Власник атомарно змінює допустимий статус Order кур'єра; перевіряє поточний стан і конфлікти угод. Повтор того самого статусу не створює зміни; Cancelled та Fulfilled захищені. Повертає результат зміни. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51620, 51621, 51622, 51623, 51624, 51625, 51626, 51627, 51628, 51629, 51630.

| Параметр | Тип | Опис |
|---|---|---|
| `@OrderId` | `bigint` | ID Order відповідного типу, власника перевіряє процедура. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@NewStatusCode` | `varchar(64)` | Бажаний фізичний статус Order; процедура перевіряє допустимість переходу. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51620 | Invalid Order status parameters. |
| 51621 | Invalid target Order status. |
| 51622 | Failed to lock Order. |
| 51623 | Order not found. |
| 51624 | Actor does not own this Order. |
| 51625 | Cancelled Order is immutable. |
| 51626 | Fulfilled Order is immutable. |
| 51627 | Invalid Order status transition. |
| 51628 | Order has an active deal. |
| 51629 | Order has an active interaction. |
| 51630 | Order status update failed. |

### `SetDeliveryRequesterOrderStatus`

Власник атомарно змінює допустимий статус Order замовника; перевіряє поточний стан і конфлікти угод. Повтор того самого статусу не створює зміни; Cancelled та Fulfilled захищені. Повертає результат зміни. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 51620, 51621, 51622, 51623, 51624, 51625, 51626, 51627, 51628, 51629, 51630.

| Параметр | Тип | Опис |
|---|---|---|
| `@OrderId` | `bigint` | ID Order відповідного типу, власника перевіряє процедура. |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |
| `@NewStatusCode` | `varchar(64)` | Бажаний фізичний статус Order; процедура перевіряє допустимість переходу. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 51620 | Invalid Order status parameters. |
| 51621 | Invalid target Order status. |
| 51622 | Failed to lock Order. |
| 51623 | Order not found. |
| 51624 | Actor does not own this Order. |
| 51625 | Cancelled Order is immutable. |
| 51626 | Fulfilled Order is immutable. |
| 51627 | Invalid Order status transition. |
| 51628 | Order has an active deal. |
| 51629 | Order has an active interaction. |
| 51630 | Order status update failed. |

### `TerminateTrustedConnection`

Припиняє активний довірений зв'язок його стороною, під блокуванням пари; активні погоджені угоди з цим учасником перешкоджають припиненню. Фіксує час і виконавця, не видаляє історію. Ефективні права passby_backend (Postflight): EXECUTE=1. Коди власних помилок: 52816, 52817, 52818, 52819, 52820, 52821, 52822.

| Параметр | Тип | Опис |
|---|---|---|
| `@ConnectionId` | `bigint` | ID прийнятого довіреного зв'язку (causedRequestId). |
| `@ActorUserId` | `bigint` | ID виконавця з довіреного контексту автентифікації, не довільний ID з клієнта. |

Власні помилки SQL (з визначення модуля; системні помилки не перелічено):

| Код | Повідомлення |
|---|---|
| 52816 | Invalid termination parameters. |
| 52817 | Trusted connection not found. |
| 52818 | Actor does not participate in the connection. |
| 52819 | Actor account is unavailable. |
| 52820 | Trusted connection is not active. |
| 52821 | Connection is used by an active agreed deal. |
| 52822 | Trusted connection termination failed. |

## Тригери


### `TR_CollaborativeDeal_ActiveTrustedConnections`

AFTER INSERT: перевіряє активність довірених зв'язків у призначеннях нової погодженої угоди. Доповнює перевірки AcceptCollaborativeDeal; не є повним механізмом авторизації. Коди власних помилок: 52823.

Батьківський об’єкт: `[dbo].[CollaborativeDeal]`. Події: INSERT.


### `TR_CollaborativeDeal_RequesterParticipant`

AFTER INSERT/UPDATE: вимагає рівно одного Sender/Receiver із прямим джерелом фактичного замовника; не допускає прямого джерела іншого замовника. Не замінює перевірки активності та належності інших учасників у процедурі. Коди власних помилок: 52919.

Батьківський об’єкт: `[dbo].[CollaborativeDeal]`. Події: INSERT, UPDATE.


### `TR_DelivererIntent_ImmutableFinalStates`

AFTER UPDATE/DELETE: забороняє будь-яке фізичне видалення Order кур'єра та UPDATE Cancelled або Order з Fulfilled-угодою. Коди власних помилок: 51602, 51603, 51160.

Батьківський об’єкт: `[dbo].[DelivererIntent]`. Події: DELETE, UPDATE.


### `TR_DeliveryRequesterIntent_ImmutableFinalStates`

AFTER UPDATE/DELETE: забороняє будь-яке фізичне видалення Order замовника та UPDATE Cancelled або Order з Fulfilled-угодою. Коди власних помилок: 51604, 51605, 51161.

Батьківський об’єкт: `[dbo].[DeliveryRequesterIntent]`. Події: DELETE, UPDATE.


### `TR_PricingPolicy_BlockInsertDelete`

AFTER INSERT/DELETE: відхиляє додавання або видалення записів політики комісії; зміна ставки через UPDATE з temporal history. Коди власних помилок: 51001.

Батьківський об’єкт: `[dbo].[PricingPolicy]`. Події: DELETE, INSERT.


### `TR_UserAccount_CreateUserSettings`

AFTER INSERT: створює UserSettings для нових акаунтів і забороняє створення акаунта з уже підтвердженим телефоном. Підтвердження після створення через ConfirmUserPhoneNumber. Коди власних помилок: 52709.

Батьківський об’єкт: `[dbo].[UserAccount]`. Події: INSERT.


## Явні дозволи `passby_backend`

Знімок 287 явних дозволів. Не змінюються скриптом документації.
| Scope | Target | Колонка | Permission | State | Grantor |
|---|---|---|---|---|---|
| DATABASE | DATABASE | — | CONNECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[AcceptCollaborativeDeal] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[AcceptInteractionContext] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[AcquireInteractionIntentLocks] | — | EXECUTE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AcquireTrustedConnectionPairLock] | — | EXECUTE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AllowedProposedRole] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AllowedProposedRole] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AllowedProposedRole] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AssertTrustedConnectionUsersEligible] | — | EXECUTE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AttemptStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AttemptStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[AttemptStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicyHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicyHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicyHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicy] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicy] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ChatAccessPolicy] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[CloseInteractionContext] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CollaborativeDeal] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[CollaborativeDeal] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[CollaborativeDeal] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[CompleteCollaborativeDeal] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConfirmDealDeliveryStage] | — | EXECUTE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConfirmDealDelivery] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConfirmDealHandover] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConfirmUserPhoneNumber] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConnectionStatusCode] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConnectionStatusCode] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ConnectionStatusCode] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateDealParticipant] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateDelivererOrder] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateDeliveryRequesterOrder] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateIdentityVerification] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateInteractionContext] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreatePaymentOperationAttempt] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateReviewToUser] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[CreateTrustedConnectionRequest] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealEditableFields] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealEditableFields] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealEditableFields] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealExecutionStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealExecutionStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealExecutionStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealNegotiation] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealNegotiation] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealNegotiation] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantSource] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantSource] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantSource] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipantStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipant] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipant] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealParticipant] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipantStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipantStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipantStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipant] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipant] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealPhoneParticipant] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevisionChange] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevisionChange] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevisionChange] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevision] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevision] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DealRevision] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntentHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntentHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntentHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | authorDelivererUserId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | createdAtUtc | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | delivererIntentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | orderStatusCode | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | validFrom | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DelivererIntent] | validTo | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[Deliverer] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntentHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntentHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntentHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | authorDeliveryRequesterUserId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | createdAtUtc | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | deliveryRequesterIntentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | deliveryRequesterShipmentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | orderStatusCode | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | validFrom | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterIntent] | validTo | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterShipmentHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterShipmentHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterShipmentHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterShipment] | deliveryRequesterShipmentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequesterShipment] | ownerDeliveryRequesterUserId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliveryRequester] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliverySecret] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliverySecret] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliverySecret] | — | SELECT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[DeliverySecret] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[FailCollaborativeDeal] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[FindUserByConfirmedPhoneNumber] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[GetDealDeliverySecretForVerification] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[GetNextDealPaymentOperation] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[GetUserTrustedConnections] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[IDCardData] | documentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[IdentityVerification] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[IdentityVerification] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[IdentityVerification] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[IdentityVerification] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionContext] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionContext] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionParticipantRole] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionParticipantRole] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionParticipantRole] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[InteractionStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[MerchantAccount] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[MerchantAccount] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[MerchantAccount] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[OrderStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[OrderStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[OrderStatus] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ParticipantRole] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ParticipantRole] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ParticipantRole] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PasswordCredential] | credentialId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PaymentOperationType] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PaymentOperationType] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PaymentOperationType] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicyHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicyHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicyHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicy] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicy] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[PricingPolicy] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ProposeDealRevision] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[RejectInteractionContext] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[RequestInitiator] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[RequestInitiator] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[RequestInitiator] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[RespondDealPhoneParticipant] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[RespondTrustedConnectionRequest] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[ReviewToUser] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ReviewToUser] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ReviewToUser] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[SearchCompatibleOrders] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[SelectDealPaymentMethod] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[SelectedPaymentMethod] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[SelectedPaymentMethod] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[SelectedPaymentMethod] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[SendUserMessage] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[SetDelivererOrderStatus] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[SetDeliveryRequesterOrderStatus] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[TerminateTrustedConnection] | — | EXECUTE | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnectionRequest] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnectionRequest] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnectionRequest] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnection] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnection] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[TrustedConnection] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserAccount] | credentialId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserAccount] | phoneConfirmedAtUtc | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserAccount] | phoneNumber | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserAccount] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserMessage] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserMessage] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserMessage] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserPaymentMethod] | paymentMethodId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserPaymentMethod] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserSettings] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserSettings] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[UserSettings] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ValidatedDocument] | documentId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ValidatedDocument] | userId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[ValidatedDocument] | verificationProviderId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[VerificationOutcome] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[VerificationOutcome] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[VerificationOutcome] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[VerificationOutcome] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[VerificationProvider] | providerId | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[WFPOperationAttempt] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[WFPOperationAttempt] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[WFPOperationAttempt] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vCollaborativeDealDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vCollaborativeDealDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vCollaborativeDealDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealDeliveryState] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealDeliveryState] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealDeliveryState] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealParticipantDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealParticipantDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealParticipantDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentReversalDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentReversalDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentReversalDetails] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentReversalDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentState] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentState] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPaymentState] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPhoneParticipantDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPhoneParticipantDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealPhoneParticipantDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRepeatedPaymentOperations] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRepeatedPaymentOperations] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRepeatedPaymentOperations] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRepeatedPaymentOperations] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealReviewEligibility] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealReviewEligibility] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealReviewEligibility] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealReviewEligibility] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRevisionDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRevisionDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealRevisionDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealSelectedPaymentMethod] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealSelectedPaymentMethod] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDealSelectedPaymentMethod] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererIntentDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererIntentDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererIntentDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererPublicOrderDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererPublicOrderDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererPublicOrderDetails] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDelivererPublicOrderDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterIntentDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterIntentDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterIntentDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterPublicOrderDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterPublicOrderDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterPublicOrderDetails] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vDeliveryRequesterPublicOrderDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionContextDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionContextDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionContextDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionParticipant] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionParticipant] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vInteractionParticipant] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vTrustedConnectionDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vTrustedConnectionDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vTrustedConnectionDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserActivityStatistics] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserActivityStatistics] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserActivityStatistics] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserActivityStatistics] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserDealActivity] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserDealActivity] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserDealActivity] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserDealActivity] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserGeographicActivity] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserGeographicActivity] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserGeographicActivity] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserGeographicActivity] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserInteractionActivity] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserInteractionActivity] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserInteractionActivity] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserInteractionActivity] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserOrderHistory] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserOrderHistory] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserOrderHistory] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserOrderHistory] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPaymentMethodDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPaymentMethodDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPaymentMethodDetails] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPaymentMethodDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPublicProfile] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPublicProfile] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPublicProfile] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserPublicProfile] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserReviewDetails] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserReviewDetails] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserReviewDetails] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserReviewDetails] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserRoleRating] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserRoleRating] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserRoleRating] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserRoleRating] | — | UPDATE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserVerificationStatus] | — | DELETE | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserVerificationStatus] | — | INSERT | DENY | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserVerificationStatus] | — | SELECT | GRANT | dbo |
| OBJECT_OR_COLUMN | [dbo].[vUserVerificationStatus] | — | UPDATE | DENY | dbo |
| SCHEMA | [dbo] | — | DELETE | DENY | dbo |
| SCHEMA | [dbo] | — | INSERT | GRANT | dbo |
| SCHEMA | [dbo] | — | SELECT | GRANT | dbo |
| SCHEMA | [dbo] | — | UPDATE | GRANT | dbo |
