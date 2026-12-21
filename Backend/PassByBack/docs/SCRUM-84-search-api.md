# Поиск по выбранному заказу

Реализованы оба направления и просмотр деталей. На локальном графе Украины и Azure SQL 20.12.2026 проверены оба направления поиска. 21.12.2026 повторно проверены детали курьера 180 для заказа 264 с настоящим OSRM и пределом привязки 1000 м. Это не проверка развёртывания Vercel.

**Проверка привязки.** По согласованию для каждой точки применяется радиус 1000 м по умолчанию, настраиваемый через `Routing:MaxSnapDistanceMeters`. Backend передаёт `radiuses` и проверяет каждое возвращённое `waypoints[].distance`. `NoSegment` даёт 422 `routing_no_segment`, чрезмерное возвращённое расстояние — 422 `routing_snap_too_far`, отсутствующие или некорректные данные — 502 `routing_invalid_response`. Это защищает от выявленного случая, когда граф Киева привязал точку Харькова к дороге примерно в 391 км. Радиус не гарантирует качество графа или достижимость дороги и может отклонить неточные либо удалённые от дороги точки.

Проверка деталей `GET /api/deliverer/orders/search/180?initiatorOrderId=264` 21.12.2026 выполнилась локально за 32,363 с и вернула 200, исходное время 1575,6 с, с доставкой 3386,5 с и разницу 1810,9 с. Максимальная привязка тестового маршрута составила около 403 м. Маршрутная геометрия и пробки не проверялись.

## Авторизация и собственный заказ

Все запросы требуют `Authorization: Bearer <accessToken>`. Действующий пользователь и его роли определяются сервером из JWT и актуальных ролевых данных. При выборе поиска курьером необходима активная роль Deliverer, при выборе поиска заказчиком — DeliveryRequester. `initiatorOrderId` — положительный BIGINT собственного актуально доступного заказа соответствующей роли. Заказчик выбирает заказ, а не идентификатор посылки. Процедура проверяет принадлежность, доступность профиля и флаг `isAvailableAsInitiator`.

Для выбора заказов используются существующие `GET /api/deliverer/orders` и `GET /api/activity/requester/orders?onlyAvailableAsInitiator=true`. Доступность может измениться после получения списка. Сам поиск её проверяет заново.

## Поиск

|Кто ищет|Метод и путь|Идентификатор инициатора|
|---|---|---|
|Курьер|`GET /api/requester/orders/search`|Собственный `delivererIntentId`|
|Заказчик|`GET /api/deliverer/orders/search`|Собственный `deliveryRequesterIntentId`|

Параметры обоих направлений для поиска по ID. `initiatorOrderId` обязателен для поиска заказчиков и опционален для поиска курьеров ради совместимости с ручным поиском. `useWeight`, `useLength`, `useDepth`, `useHeight`, `usePrice` — optional bool, каждый по умолчанию true. Значения для сравнения берутся из текущих заказов и посылки. `sortBy` может быть опущен или равен `detourAsc`. `page` от 1 до 1000000, по умолчанию 1. `pageSize` от 1 до 100, по умолчанию 20.

Примеры с ID, проверенными в БД 20.12.2026. Данные могут измениться.

```http
GET /api/requester/orders/search?initiatorOrderId=180&usePrice=true&page=1&pageSize=20
Authorization: Bearer <accessToken>

GET /api/deliverer/orders/search?initiatorOrderId=264&useHeight=false&sortBy=detourAsc&page=1&pageSize=20
Authorization: Bearer <accessToken>
```

Процедура `dbo.SearchCompatibleOrders` выполняет предварительный отбор по включённым параметрам, доступности и разным владельцам. Географический фильтр включён с порогом 25000 м. Эта геодезическая оценка отсекает некоторые маршруты ещё до дорожного расчёта. Это согласованное ограничение и не равнозначно ограничению времени объезда. По оставшимся кандидатам OSRM получает сначала S → E, затем S → P → D → E. `detourSeconds = deliverySeconds - originalSeconds`. После расчёта всех допустимых маршрутов выполняется сортировка по detourSeconds по возрастанию и ID цели по убыванию при равенстве. Затем применяется пагинация. Прошедшие отправления автоматически не исключаются. Поиск рекомендательный и не резервирует заказы.

Ответ 200 содержит `items`, `page`, `pageSize`, `hasMore`. Каждый элемент содержит `order` и `compatibility`. В `order` находятся идентификаторы обоих заказов и авторов, ID посылки, `startLatitude`, `startLongitude`, `endLatitude`, `endLongitude`, `receivingLatitude`, `receivingLongitude`, `destinationLatitude`, `destinationLongitude`, `departureTimeAtUtc`, `targetCreatedAtUtc`, четыре nullable `availableMax*`, nullable `minRewardReceived`, `maxRewardReceived`, `minPriceWithoutCommission`, `maxPriceWithoutCommission`, название и nullable описание посылки, её вес и три размера. Также возвращаются `authorGivenName`, `authorFamilyName`, `authorAverageRating`, `authorReviewCount`, `authorIsVerified` для автора найденного заказа. Для перехода к профилю используйте ID автора цели и `GET /api/users/{userId}/public-profile?role=Deliverer` либо `role=DeliveryRequester`.

`compatibility` содержит `originalSeconds`, `deliverySeconds`, `detourSeconds`. Время и дата выдаются UTC. Пустая выдача имеет `items: []` и `hasMore: false`. Offset-пагинация не фиксирует снимок между разными запросами. Если повторная проверка обнаруживает изменение заказов или списка кандидатов, возвращается 409.

Пример формы ответа. Числа условные и не являются результатом реального маршрутизатора.

```json
{
  "items": [{
    "order": {
      "delivererIntentId": 180, "authorDelivererUserId": 19,
      "deliveryRequesterIntentId": 264, "authorDeliveryRequesterUserId": 74,
      "deliveryRequesterShipmentId": 265,
      "startLatitude": 50.45, "startLongitude": 30.52,
      "endLatitude": 50.46, "endLongitude": 30.54,
      "receivingLatitude": 50.45, "receivingLongitude": 30.53,
      "destinationLatitude": 50.46, "destinationLongitude": 30.53,
      "departureTimeAtUtc": "2027-01-13T11:32:08Z", "targetCreatedAtUtc": "2026-12-01T10:00:00Z",
      "availableMaxWeight": 4.5, "availableMaxLength": 30, "availableMaxDepth": 22, "availableMaxHeight": 25,
      "minRewardReceived": 442.50, "maxRewardReceived": 492.50,
      "minPriceWithoutCommission": 448, "maxPriceWithoutCommission": 498,
      "shipmentName": "Пример", "shipmentDescription": null, "shipmentWeight": 1.75,
      "shipmentLength": 14, "shipmentDepth": 12, "shipmentHeight": 8,
      "authorGivenName": null, "authorFamilyName": null, "authorAverageRating": null,
      "authorReviewCount": 0, "authorIsVerified": true
    },
    "compatibility": { "originalSeconds": 600, "deliverySeconds": 750, "detourSeconds": 150 }
  }],
  "page": 1, "pageSize": 20, "hasMore": false
}
```

Повторная проверка не блокирует данные. Изменение после неё остаётся возможным, поэтому создание взаимодействия повторно проверяет доступность атомарно.

## Детали

```http
GET /api/requester/orders/search/264?initiatorOrderId=180
Authorization: Bearer <accessToken>

GET /api/deliverer/orders/search/180?initiatorOrderId=264&useHeight=false
Authorization: Bearer <accessToken>
```

Путь содержит ID найденного заказа, query — ID собственного и те же флаги, что использовались в поиске. Ответ — один объект `order` и `compatibility`, той же формы, что элемент поиска. Проверка доступности и расчёт выполняются заново. Если цель больше не доступна или не проходит включённые критерии, результат 404. Детали не создают взаимодействия.

## Совместимость ручного поиска

`GET /api/deliverer/orders/search` без `initiatorOrderId` продолжает принимать прежние `departureFrom`, `departureTo`, `weight`, `length`, `depth`, `height`, `minReward`, `maxReward`, `sortBy`, `page`, `pageSize` и возвращать прежний формат `items`. При переданном ID ручные фильтры запрещены. Флаги `use*` без ID дают 400. Прежние сортировки `rewardAsc`, `rewardDesc`, `departureSoonest` действуют только в ручном режиме.

## Ошибки и ограничения

* 400 — некорректные параметры, ID, страницы или смешение режимов.
* 401 — недействительный JWT, 403 — отсутствует нужная роль или недоступен профиль инициатора.
* 404 — собственный заказ отсутствует, чужой или недоступен, либо цель не найдена или больше не проходит отбор.
* 409 `search_changed` — состав кандидатов или данные пары изменились во время расчёта. Повторите поиск.
* 422 `too_many_candidates` — найдено более 250 кандидатов после SQL-отбора. Результат не усечён. `routing_no_segment` — OSRM не смог привязать точку в пределах радиуса. `routing_snap_too_far` — возвращённая привязка дальше настроенного предела. `original_route_unavailable` — базовый маршрут отсутствует.
* 502 `routing_invalid_response` или `negative_detour` — некорректный ответ маршрутизатора или отрицательная разница. 503 `routing_not_configured` или `routing_unavailable` — сервис не настроен или недоступен. 504 `routing_timeout` — таймаут. Не возвращается неполная отсортированная выдача.

Если OSRM сообщает `NoRoute` для маршрута доставки, этот кандидат исключается. `NoSegment` и отсутствие базового маршрута завершают запрос ошибкой. Сервис не отличает отсутствие дороги от отсутствия покрытия карты, поэтому область графа должна покрывать все участвующие точки и дороги. Детали с недоступным маршрутом доставки вернут 404. На один экземпляр backend допускается не более четырёх одновременных запросов к OSRM, таймаут одного запроса 15 секунд и общего расчёта 50 секунд. Лимит кандидатов, таймауты и ошибки — решения первой версии, их нужно проверить на стенде. Суммарная конкуренция масштабируется с количеством экземпляров backend.

20.12.2026 одноразовый read-only замер вызова процедуры на Azure SQL для D180 и R264 занял примерно 4.2 и 4.4 секунды соответственно. Каждый запрос backend вызывает процедуру дважды для проверки изменений и дополнительно читает проекции, затем обращается к OSRM. Это не нагрузочное измерение и не SLA. Необходимо измерить полное время в целевом окружении и сопоставить с лимитом Vercel.

Конфигурация и подготовка графа описаны в [SCRUM-84-OSRM-setup.md](SCRUM-84-OSRM-setup.md). Провайдер получает только координаты. Параметры маршрута не записываются приложением в логи через HttpClientFactory, но настройки прокси OSRM также должны исключать логирование точных URL.
