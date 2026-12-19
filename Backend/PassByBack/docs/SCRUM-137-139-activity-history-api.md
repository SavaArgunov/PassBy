# История активности SCRUM-137–139

Маршруты требуют Bearer JWT и активную роль. ID пользователя берётся из токена.

`GET /api/activity/history/orders?role=Deliverer&result=Fulfilled&page=1&pageSize=20` возвращает собственные завершённые и отменённые заказы из `vUserOrderHistory`. role обязателен и принимает Deliverer или DeliveryRequester. result необязателен, допустимы Fulfilled и Cancelled. Fulfilled означает наличие выполненной сделки, Cancelled — статус заказа. В ответе заказчика присутствует deliveryRequesterShipmentId. Для актуальных данных посылки используется `GET /api/activity/shipments`. `hasOrderHistoryInconsistency` передаётся из БД.

`GET /api/activity/history/orders/{orderId}/interactions?role=Deliverer&page=1&pageSize=20` возвращает взаимодействия собственного заказа. Состояние взаимодействия, архивность и возможность отправки читаются текущими. Поля interactionContextId, interactionStartAtUtc, delivererIntentId, deliveryRequesterIntentId, requestInitiatorCode, interactionStatusCode, messageCount, isArchived, canSendMessage.

## Детали взаимодействия

`GET /api/activity/history/interactions/{interactionId}` возвращает детали взаимодействия активному участнику, включая архивные взаимодействия. Пример запроса:

```http
GET /api/activity/history/interactions/19
Authorization: Bearer <accessToken>
```

На верхнем уровне возвращаются `interactionContextId`, `interactionStartAtUtc`, `delivererIntentId`, `deliveryRequesterIntentId`, `requestInitiatorCode`, `interactionStatusCode`, `messageCount`, `isArchived`, `canSendMessage`. Статус взаимодействия, число сообщений и признаки архива и отправки отражают текущее состояние. `interactionStartAtUtc` — UTC-момент начала взаимодействия.

Объект `historical` содержит версии, действовавшие на `interactionStartAtUtc`:

- `delivererOrder` содержит `snapshotDelivererId`, `startLatitude`, `startLongitude`, `endLatitude`, `endLongitude`, `departureTimeAtUtc`, `availableMaxWeight`, `availableMaxLength`, `availableMaxDepth`, `availableMaxHeight`, `minRewardReceived`, `maxRewardReceived`.
- `requesterOrder` содержит `snapshotRequesterId`, `receivingLatitude`, `receivingLongitude`, `destinationLatitude`, `destinationLongitude`, `minPriceWithoutCommission`, `maxPriceWithoutCommission`, `snapshotShipmentId`.
- `shipment` содержит `foundShipmentId`, `shipmentName`, `shipmentDescription`, `shipmentWeight`, `shipmentLength`, `shipmentDepth`, `shipmentHeight`. Посылка выбирается по ID из исторической версии заказа заказчика.

Исторический срез использует `FOR SYSTEM_TIME ALL` с условием `validFrom <= interactionStartAtUtc AND interactionStartAtUtc < validTo` для каждой базовой таблицы. Даты сериализуются в UTC, nullable-ограничения и цены остаются `null`. Координаты передаются как широта и долгота. System time соответствует началу транзакции БД.

`historical.missing` содержит `delivererOrder`, `requesterOrder`, `shipment`. Если версия отсутствует, соответствующий объект равен `null`, а флаг — `true`. Если исторический заказ заказчика отсутствует, ID его посылки неизвестен, поэтому `missing.shipment` равен `null`. Современные данные не подставляются. При отсутствии прав чтения SQL возвращается 503 с кодом `historical_data_access_unavailable`; при нескольких подходящих исторических версиях возвращается ошибка 500. 404 означает отсутствие взаимодействия или доступа участника, 401/403 — отсутствие действительной аутентификации или активной роли.

`GET /api/activity/history/interactions/{interactionId}/messages?page=1&pageSize=20` возвращает сообщения доступного участнику взаимодействия, включая архивные. Поля userMessageId, userMessageText, sentAtUtc, authorUserId. Сортировка по времени и ID по убыванию.

`GET /api/activity/history/interactions/{interactionId}/deals?page=1&pageSize=20` возвращает доступные пользователю связанные сделки: dealId, status, createdAtUtc, isAgreed, isActive, isFinalized, isHandoverConfirmed, isDeliveryConfirmed. Подробные текущие условия и финансовый результат доступны через `GET /api/deals/{dealId}`. Все пагинированные ответы имеют `{items,page,pageSize,hasMore}`; defaults 1/20, pageSize до 100.

Список заказов и текущие данные посылок отражают актуальное состояние. Исходные условия доступны в деталях взаимодействия. БД не хранит отдельную историю статусов InteractionContext, текущий статус не является историческим событием. Отсутствие доступа возвращает 404; отсутствие активной роли 403.

