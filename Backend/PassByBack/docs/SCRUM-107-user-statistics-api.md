# Общая статистика пользователя

`GET /api/statistics/me` возвращает общую статистику авторизованного пользователя по обеим ролям. Необходимо передать `Authorization: Bearer <accessToken>`. Тело запроса и параметры не требуются. Пользователь определяется по токену.

Ответ `200 OK`:

```json
{
  "dealsAndDeliveries": {
    "totalDealCount": 2,
    "agreedDealCount": 1,
    "activeDealCount": 0,
    "draftDealCount": 0,
    "fulfilledDealCount": 1,
    "failedDealCount": 1,
    "undefinedDealCount": 0,
    "handoverConfirmedCount": 1,
    "deliveryConfirmedCount": 1,
    "dealSuccessRatePercent": 50.00
  },
  "uniqueUsers": {
    "uniqueCounterpartyCount": 3,
    "uniqueMutualCounterpartyCount": 2
  },
  "roles": {
    "delivererInteractionCount": 3,
    "deliveryRequesterInteractionCount": 1,
    "mostPopularRoleCode": "Deliverer",
    "isRolePopularityTied": false
  },
  "interactions": {
    "totalInteractionCount": 4,
    "unilateralInteractionCount": 1,
    "mutualInteractionCount": 2,
    "rejectedInteractionCount": 1
  }
}
```

Счётчики — целые 64-битные числа. `totalDealCount` считает циклы переговоров, `agreedDealCount` — заключённые сделки. `activeDealCount` включает активные неопределённые состояния. Остальные счётчики сделок соответствуют состояниям Draft, Fulfilled, Failed и неопределённому состоянию. Счётчики подтверждений учитывают передачу курьеру и вручение получателю. `dealSuccessRatePercent` — decimal в процентах, доля Fulfilled среди Fulfilled и Failed, или `null`, если финализированных циклов нет.

Поля `uniqueCounterpartyCount` и `uniqueMutualCounterpartyCount` считают разных основных контрагентов во всех и во взаимных взаимодействиях соответственно. Счётчики взаимодействий по ролям определяют `mostPopularRoleCode`, который равен `Deliverer`, `DeliveryRequester` или `null`. При равных ненулевых количествах `isRolePopularityTied` равен `true`. При отсутствии активности он равен `false`. Поле допускает `null` по SQL-метаданным.

Группа `interactions` содержит общее число и количества в состояниях Unilateral, Mutual и Rejected. Статусы соответствуют текущему состоянию взаимодействий.

Пример нового пользователя:

```json
{
  "dealsAndDeliveries": {
    "totalDealCount": 0,
    "agreedDealCount": 0,
    "activeDealCount": 0,
    "draftDealCount": 0,
    "fulfilledDealCount": 0,
    "failedDealCount": 0,
    "undefinedDealCount": 0,
    "handoverConfirmedCount": 0,
    "deliveryConfirmedCount": 0,
    "dealSuccessRatePercent": null
  },
  "uniqueUsers": { "uniqueCounterpartyCount": 0, "uniqueMutualCounterpartyCount": 0 },
  "roles": {
    "delivererInteractionCount": 0,
    "deliveryRequesterInteractionCount": 0,
    "mostPopularRoleCode": null,
    "isRolePopularityTied": false
  },
  "interactions": {
    "totalInteractionCount": 0,
    "unilateralInteractionCount": 0,
    "mutualInteractionCount": 0,
    "rejectedInteractionCount": 0
  }
}
```

`401 Unauthorized` означает отсутствующий или недействительный токен либо недоступный аккаунт. `500 Internal Server Error` означает ошибку получения данных, включая отсутствие ожидаемой строки статистики. Формат тела ошибки зависит от настроек сервера.

Источник данных — `dbo.vUserActivityStatistics`, строка `All` для текущего пользователя. Запрос не вычисляет показатели на стороне backend.
