# Поиск курьеров: контракт SCRUM-60

Дата: 2026-11-29. Реализованный этап: обычные фильтры и сортировка.
Расширяет базовый поиск из «Готовые контракты.docx», сохраняя маршрут и ответ.

## Запрос и доступ

`GET /api/deliverer/orders/search`

Тело не требуется. Заголовок: `Authorization: Bearer <accessToken>`.
Необходима доступная роль `DeliveryRequester`; наличие второй роли `Deliverer`
не мешает поиску. Действуют существующие проверки JWT, блокировки аккаунта и роли.
Пользователь определяется из JWT (`sub`), передавать userId не нужно.

Выдаются CURRENT-данные `dbo.vDelivererIntentDetails` с
`isAvailableAsTarget = 1`, исключая заказы текущего пользователя.
По аудиту это Published-заказы без активной или Fulfilled-сделки; Draft-сделка
также резервирует заказ. Наличие результатов поиска не гарантирует доступность
при последующем создании взаимодействия.

## Query-параметры

Все параметры необязательные. Отсутствие фильтра означает отсутствие ограничения.
Для nullable query-параметров null передаётся **отсутствием параметра**:
строка `null` не является допустимым значением.
Числа передаются с десятичной точкой.

| Параметр | C# / значение в HTTP | Default | Ограничения и смысл |
| --- | --- | --- | --- |
| page | int / integer | 1 | 1..1 000 000 |
| pageSize | int / integer | 20 | 1..100 |
| departureFrom | DateTimeOffset? / ISO 8601 string | null | Нижняя включительная граница отправления |
| departureTo | DateTimeOffset? / ISO 8601 string | null | Верхняя включительная граница отправления |
| weight | decimal? / number | null | Вес посылки, кг; > 0, максимум 999999999.999, до 3 знаков после точки |
| length | decimal? / number | null | Длина посылки, см; те же числовые ограничения |
| depth | decimal? / number | null | Глубина посылки, см; те же числовые ограничения |
| height | decimal? / number | null | Высота посылки, см; те же числовые ограничения |
| minReward | decimal? / number | null | Нижняя граница цены без комиссии; 0..9999999999999999.99, до 2 знаков после точки |
| maxReward | decimal? / number | null | Верхняя граница цены без комиссии; те же числовые ограничения |
| sortBy | string? / string | null | Точные значения: rewardAsc, rewardDesc, departureSoonest |

Дополнительные конечные нули допустимы (`1.0000` равно `1`); значения не
округляются до разрешённого масштаба. Ограничения decimal соответствуют
`decimal(12,3)` для вместимости и `decimal(18,2)` для денег.

Время: `YYYY-MM-DDTHH:mm[:ss[.fffffff]]Z` либо
`YYYY-MM-DDTHH:mm[:ss[.fffffff]]±HH:mm`. Явный часовой пояс обязателен;
секунды и дробная часть необязательны, максимум 7 дробных цифр. Примеры:
`2026-12-01T10:00:00Z`, `2026-12-01T12:00:00.1234567+02:00`.
В URL знак `+` кодируется как `%2B`. Значения приводятся к UTC с точностью
до 100 нс. Указание одной даты без времени или времени без зоны даёт 400.
Повторное указание одного параметра даты также даёт 400.

## Семантика фильтров

Все указанные фильтры применяются через AND в SQL до сортировки и пагинации.
Temporal History не используется.

- Отправление: `departureTimeAtUtc >= departureFrom UTC` и
  `departureTimeAtUtc <= departureTo UTC`.
- Вместимость: каждое ограничение курьера должно быть >= соответствующего
  параметра посылки **либо NULL**. NULL означает отсутствие установленного
  ограничения, а не подтверждённую вместимость. Габариты сравниваются по своим
  осям, без поворота посылки.
- Цена: пересечение включительных диапазонов.
  Для `minReward` проверяется `maxRewardReceived >= minReward OR maxRewardReceived IS NULL`.
  Для `maxReward` проверяется `minRewardReceived <= maxReward OR minRewardReceived IS NULL`.
  NULL нижней/верхней границы означает отсутствие соответствующего ограничения;
  обе NULL — договорная цена. Нулевая цена разрешена. Все суммы без комиссии;
  новый параметр валюты этим контрактом не вводится.

Пример: диапазон курьера [100, 200] подходит запросу [150, 250] и запросу
[200, 200], но не [201, 250]. Полное вложение диапазонов не требуется.

## Сортировка и пагинация

| sortBy | Порядок |
| --- | --- |
| отсутствует | `createdAtUtc DESC, delivererIntentId DESC`, как в базовом поиске |
| rewardAsc | `minRewardReceived ASC`, NULL в конце |
| rewardDesc | `minRewardReceived DESC`, NULL в конце |
| departureSoonest | Предстоящие отправления (>= одного UTC now для запроса) по возрастанию времени; затем прошедшие по убыванию времени, от недавних к давним |

Во всех режимах последний критерий — `delivererIntentId DESC`.
Без фильтра по времени прошедшие отправления не исключаются.

Сначала БД применяет фильтры и сортировку, затем OFFSET/FETCH на `pageSize + 1`
строк. Лишняя строка используется только для вычисления `hasMore` и в `items`
не попадает. Пустая и страница за концом списка возвращают 200 с `items: []`
и `hasMore: false`. Общее число результатов не возвращается.
При конкурентном изменении данных offset-пагинация между запросами может
давать пропуски или повторения; ID устраняет неоднозначность порядка при равных
значениях, но не фиксирует снимок выдачи.

## Примеры

Совместимый запрос без новых параметров:

```http
GET /api/deliverer/orders/search?page=1&pageSize=20
Authorization: Bearer <accessToken>
```

Комбинированный запрос:

```http
GET /api/deliverer/orders/search?departureFrom=2026-12-01T12:00:00%2B02:00&departureTo=2026-12-02T10:00:00Z&weight=5.5&length=40&depth=30&height=20&minReward=100&maxReward=300&sortBy=departureSoonest&page=1&pageSize=20
Authorization: Bearer <accessToken>
```

Ответ 200 (структура не изменилась):

```json
{
  "items": [
    {
      "delivererIntentId": 11,
      "startLatitude": 48.4647,
      "startLongitude": 35.0462,
      "endLatitude": 47.8388,
      "endLongitude": 35.1396,
      "departureTimeAtUtc": "2026-12-01T10:00:00.1234567Z",
      "availableMaxWeight": 10.000,
      "availableMaxLength": null,
      "availableMaxDepth": 60.000,
      "availableMaxHeight": 60.000,
      "minRewardReceived": 100.00,
      "maxRewardReceived": 250.00
    }
  ],
  "page": 1,
  "pageSize": 20,
  "hasMore": false
}
```

`delivererIntentId` — int64; координаты — number (широта/долгота);
`departureTimeAtUtc` — ISO 8601 UTC; вместимость и обе границы цены — number/null.
Поля `page`, `pageSize` — integer, `hasMore` — boolean.

## Ошибки

- 400 Bad Request: неверные типы/формат, выход за диапазон или масштаб decimal,
  неположительный вес/габарит, отрицательная цена, minReward > maxReward,
  departureFrom > departureTo после UTC-нормализации, дата без зоны,
  неизвестная сортировка (включая пустую строку), неверная пагинация.
- 401 Unauthorized: отсутствующий, недействительный, истёкший JWT или
  недоступный аккаунт по существующей проверке аутентификации.
- 403 Forbidden: нет доступной роли DeliveryRequester.
- 500 Internal Server Error: непредвиденная ошибка; существующая обработка
  серверных ошибок не менялась.

Валидация использует существующий ASP.NET Core `ValidationProblemDetails`
(поля `type`, `title`, `status`, `errors`, `traceId`).
Тексты ошибок и регистр ключей в `errors` не являются отдельным стабильным
контрактом; фронт должен ориентироваться на HTTP-код и имена полей без учёта
регистра.

Пример 400:

```json
{
  "type": "https://tools.ietf.org/html/rfc9110#section-15.5.1",
  "title": "One or more validation errors occurred.",
  "status": 400,
  "errors": {
    "Weight": ["Weight must be positive and fit decimal(12,3)."]
  },
  "traceId": "<request trace id>"
}
```

## Граница этапа

Географический подбор, координаты как фильтры, радиусы, расчёты расстояний,
`maxDetourMinutes` и `detourAsc` не входят в реализованный API.
Отдельный этап должен использовать routing provider и метрику
`DetourTime = DeliveryRouteDuration - OriginalRouteDuration`.
Два режима фронта (ручной поиск и поиск по выбранному заказу) могут использовать
этот endpoint, передавая реализованные фильтры вручную или из выбранной посылки.

## Проверки

Из каталога backend:

```powershell
dotnet build PassByBack.csproj
dotnet run --project tests/PassByBack.Search.Tests/PassByBack.Search.Tests.csproj
```

Набор проверок — исполняемый regression runner с ненулевым кодом выхода при
ошибке, без зависимости от отдельного test framework. `dotnet test` сам по себе
его не запускает. Используется тестовый InMemory-провайдер и локальный HTTP-хост;
для проверки SQL используется настоящий SQL Server-провайдер EF с перехватом
команд и запретом открытия соединения. Проверяются текущая форма ответа,
фильтры, NULL, границы, пересечение цен, сортировки, пагинация, ошибки и
существующие JWT/role policy/events с тестовым хранилищем ролей.

Это не интеграционный прогон на SQL Server: определение view, реальные планы
запросов, производительность и конкуренция живой БД требуют отдельного
тестового окружения. Схема и исходные аудитные документы не изменяются.
