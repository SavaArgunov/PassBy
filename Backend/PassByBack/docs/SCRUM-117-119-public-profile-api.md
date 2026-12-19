# Публичный профиль пользователя (SCRUM-117, SCRUM-118, SCRUM-119)

## GET /api/users/{userId}/public-profile?role=Deliverer

Возвращает публичный профиль выбранного пользователя в конкретной роли. Доступен как до начала взаимодействия, так и во время него. Наличие взаимодействия между пользователями не требуется.

Необходим `Authorization: Bearer <accessToken>` действующего пользователя с хотя бы одной активной ролью `Deliverer` или `DeliveryRequester`. `userId` — положительный идентификатор просматриваемого аккаунта (SQL BIGINT, C# long), а не идентификатор заказа. Параметр `role` обязателен и принимает `Deliverer` или `DeliveryRequester`, без учёта регистра. Профиль и статистика пользователя с двумя ролями возвращаются для запрошенной роли. Тело запроса отсутствует.

Пример запроса:

```http
GET /api/users/42/public-profile?role=Deliverer
Authorization: Bearer <accessToken>
```

Ответ `200 OK` (пример с отзывами и завершёнными сделками):

```json
{
  "userId": 42,
  "roleCode": "Deliverer",
  "givenName": "Олександр",
  "familyName": "Приклад",
  "registeredAtUtc": "2026-11-20T14:30:00Z",
  "isVerified": true,
  "rating": {
    "averageRating": 4.50,
    "reviewCount": 6,
    "hasRating": true
  },
  "statistics": {
    "fulfilledDealCount": 8,
    "failedDealCount": 2,
    "dealSuccessRatePercent": 80.00
  }
}
```

Пример ответа для верифицированного пользователя без отзывов и сделок:

```json
{
  "userId": 43,
  "roleCode": "DeliveryRequester",
  "givenName": "Марія",
  "familyName": "Приклад",
  "registeredAtUtc": "2026-12-15T10:00:00Z",
  "isVerified": true,
  "rating": {
    "averageRating": null,
    "reviewCount": 0,
    "hasRating": false
  },
  "statistics": {
    "fulfilledDealCount": 0,
    "failedDealCount": 0,
    "dealSuccessRatePercent": null
  }
}
```

При отсутствии строки статистики отображается `"statistics": null`. Это отличается от новой роли с корректной строкой нулевых счётчиков. `averageRating` — средняя оценка выбранной роли с точностью `decimal(4,2)`, `reviewCount` — целое 64-битное число. `dealSuccessRatePercent` — рассчитанная БД доля Fulfilled среди Fulfilled и Failed в процентах (`decimal(5,2)`), при отсутствии таких сделок возвращается `null`. `registeredAtUtc` — дата регистрации аккаунта на платформе, UTC.

Для полученных отзывов и рейтинга собственной активной роли (в том числе без действующей верификации) используйте `GET /api/users/{userId}/reviews?role=Deliverer`. См. [контракт просмотра отзывов и рейтинга](SCRUM-147-148-user-reviews-api.md).

| HTTP | Причина |
|---|---|
| 200 | Доступный публичный профиль выбранной роли |
| 400 | Отсутствует `role` или передана неизвестная роль |
| 401 | Отсутствует/недействителен токен, аккаунт просматривающего пользователя заблокирован или отсутствует |
| 403 | У просматривающего пользователя нет активной роли |
| 404 | Аккаунт либо выбранная роль отсутствуют, заблокированы, либо верификация не действительна |

Некорректный ID в пути (например, `0`) также приводит к 404 по ограничению маршрута. Ответы с ошибками могут иметь стандартный формат ASP.NET Core ProblemDetails. Ориентируйтесь на HTTP-код. Профиль недоступной роли возвращает одинаковый 404 до взаимодействия и во время него.

### Источники и видимость

`dbo.vUserPublicProfile` уже объединяет публичные сведения за ролью, рейтинг из `vUserRoleRating` и актуальный факт верификации из `vUserVerificationStatus`. Профиль возвращается только при `isAvailable = 1`, то есть при активных аккаунте и выбранной роли и действительной верификации. Имена выводятся только для актуально верифицированного пользователя.

`dbo.vUserActivityStatistics` присоединяется по идентификатору и коду роли. В публичный DTO входят только три согласованных показателя репутации. В ответе отсутствуют даты рождения, телефон, email, идентификаторы документов и проверок, результаты проверок, реквизиты платежей, география, данные отзывов, сведения о контрагентах и внутренние счётчики переговоров. Самостоятельная статистика `GET /api/statistics/me` и `GET /api/statistics/me/geography` сохраняет прежний контракт.

## Получение ID для открытия профиля

`GET /api/deliverer/orders/search` теперь также возвращает в каждом элементе `authorDelivererUserId`. Это добавленное поле, остальные поля, фильтры, порядок и пагинация сохраняются.

Пример элемента ответа:

```json
{
  "delivererIntentId": 11,
  "authorDelivererUserId": 42,
  "startLatitude": 48.4647,
  "startLongitude": 35.0462,
  "endLatitude": 47.8388,
  "endLongitude": 35.1396,
  "departureTimeAtUtc": "2026-12-19T15:49:25Z",
  "availableMaxWeight": null,
  "availableMaxLength": null,
  "availableMaxDepth": null,
  "availableMaxHeight": null,
  "minRewardReceived": 100.00,
  "maxRewardReceived": 250.00
}
```

Для открытия профиля курьера из этого элемента вызовите `GET /api/users/42/public-profile?role=Deliverer`.

| Точка открытия | Идентификатор |
|---|---|
| Курьерский заказ в поиске | `authorDelivererUserId`, роль `Deliverer` |
| Сделка (`GET /api/deals/{dealId}` и список) | `participants.delivererUserId` или `participants.deliveryRequesterUserId`, соответствующая роль |
| Поиск заказов заказчика курьером | Backend-маршрута в текущей ветке и `development` пока нет. При реализации передавать `authorDeliveryRequesterUserId` из `vDeliveryRequesterPublicOrderDetails`, роль `DeliveryRequester` |
| Взаимодействие до сделки | Endpoint чтения InteractionContext пока отсутствует. `vInteractionContextDetails` содержит ID заказов, `vInteractionParticipant` содержит userId и роль участника; будущий endpoint должен возвращать ID основных сторон и их роли |

Источники требований: [SCRUM-97](https://passby1.atlassian.net/browse/SCRUM-97), [SCRUM-117](https://passby1.atlassian.net/browse/SCRUM-117), [SCRUM-118](https://passby1.atlassian.net/browse/SCRUM-118), [SCRUM-119](https://passby1.atlassian.net/browse/SCRUM-119). Метаданные представлений и права SELECT сверены с Azure SQL под `passby_backend`; логика сверена с аудитом `PassBy_Audit_2026-12-15_21-39-10.json`.
