# Моя активность — API

Все маршруты требуют Bearer JWT. Идентификатор пользователя определяется сервером из токена.

## Посылки

`GET /api/activity/shipments?page=1&pageSize=20` — текущие собственные посылки роли DeliveryRequester. Ответ содержит `items`, `page`, `pageSize`, `hasMore`. Элемент содержит `deliveryRequesterShipmentId`, `shipmentName`, `shipmentDescription`, `shipmentWeight`, `shipmentLength`, `shipmentDepth`, `shipmentHeight`. Сортировка по идентификатору по убыванию.

## Заказы

`GET /api/deliverer/orders?status=Published` — существующий список заказов курьера, необязательный status фильтрует результат. Ответ остаётся массивом. Без status возвращаются все собственные заказы.

`GET /api/activity/requester/orders?status=Published&page=1&pageSize=20` — собственные заказы заказчика. Ответ содержит `items`, `page`, `pageSize`, `hasMore`. Допустимые значения status: Draft, Private, Published, Cancelled. Без параметра возвращаются все статусы. Данные заказа и посылки актуальны на момент чтения. Сортировка по созданию и ID по убыванию.

Необязательный параметр `onlyAvailableAsInitiator=true` ограничивает список заказами, которые сейчас доступны как инициатор взаимодействия. Фильтр применяется вместе с `status` до пагинации. По умолчанию он выключен. Доступность может измениться после чтения, поэтому её необходимо повторно проверить при поиске и создании взаимодействия.

## Чаты

`GET /api/activity/chats?page=1&pageSize=20` — доступные участнику активные чаты, включая чаты без сообщений. Активным считается взаимодействие, для которого `isArchived = 0` и `canSendMessage = 1`. Статус Rejected может входить в результат. Ответ содержит `items`, `page`, `pageSize`, `hasMore`. Элемент содержит `interactionContextId`, `interactionStartAtUtc`, `delivererIntentId`, `deliveryRequesterIntentId`, `requestInitiatorCode`, `interactionStatusCode`, `messageCount`, `canSendMessage`. Сортировка по началу взаимодействия и ID по убыванию.

Для пагинируемых маршрутов page от 1 до 1000000, pageSize от 1 до 100. Значения по умолчанию 1 и 20. Недопустимые параметры дают 400, отсутствие действительного JWT — 401, отсутствие необходимой активной роли — 403. Пустая выдача возвращает пустой items. Offset-страницы могут сдвигаться при изменении данных между запросами.
