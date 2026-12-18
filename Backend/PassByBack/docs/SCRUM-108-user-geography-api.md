# Географическая статистика пользователя

`GET /api/statistics/me/geography` возвращает все географические ячейки активности текущего пользователя по обеим ролям. Передайте `Authorization: Bearer <accessToken>`. Тело запроса и параметры не требуются. Пользователь определяется по токену.

Успешный ответ `200 OK`:

```json
{
  "items": [
    { "latitude": 49.84, "longitude": 24.03, "activityPointCount": 4, "distinctDealCount": 3, "activityRank": 1 },
    { "latitude": 50.45, "longitude": 30.52, "activityPointCount": 4, "distinctDealCount": 3, "activityRank": 1 },
    { "latitude": 46.48, "longitude": 30.73, "activityPointCount": 2, "distinctDealCount": 1, "activityRank": 2 }
  ]
}
```

При отсутствии данных ответ — `200 OK` и `{ "items": [] }`.

Каждый элемент представляет ячейку, сформированную базой данных по подтверждённым точкам передачи и вручения. `latitude` и `longitude` — широта и долгота её центра в градусах, SQL `decimal(9,2)`. Координаты округлены базой до 0,01 градуса. Это не GPS-трек и не точные границы географической области.

`activityPointCount` — число подтверждённых точек в ячейке. `distinctDealCount` — число различных `negotiationId` в ней. `activityRank` — ранг по убыванию числа точек, затем числа разных сделок. Используется SQL `DENSE_RANK`, поэтому несколько ячеек могут иметь одинаковый ранг. Все счётчики и ранг — 64-битные целые числа. В SQL-метаданных координаты, количества и ранг допускают `NULL`, которое передаётся как `null` без замены на ноль. Реализация представления исключает отсутствующие координаты до группировки.

Порядок выдачи — по рангу, широте и долготе. Пагинации и географических фильтров нет. `401 Unauthorized` означает отсутствующий или недействительный токен либо недоступный аккаунт. `500 Internal Server Error` означает ошибку получения данных. Формат тела ошибки зависит от настроек сервера.

Источник — `dbo.vUserGeographicActivity`, строки `All` для текущего пользователя. Представление строится на `dbo.vUserDealActivity` и `dbo.vCollaborativeDealDetails`. Оно использует координаты условий сделки и подтверждённые события исполнения. Backend не подставляет текущие координаты Order и не пересчитывает агрегацию. По документации миграции роль `passby_backend` имеет `SELECT` на представление.

## Ручная сверка с SQL Server

Выполняйте запрос с правами backend на нужном окружении. Укажите ID проверяемого аккаунта, соответствующий `sub` токена. Запрос читает то же представление, фильтр и поля, что endpoint:

```sql
DECLARE @userId bigint = 123;

SELECT latitude, longitude, activityPointCount, distinctDealCount, activityRank
FROM dbo.vUserGeographicActivity
WHERE userId = @userId AND roleCode = 'All'
ORDER BY activityRank, latitude, longitude;
```

Сравните каждую строку с `items`, включая все одинаковые первые ранги и `NULL`. Пустой результат SQL соответствует пустому массиву. Для проверки общего числа и ничьей первого ранга можно выполнить:

```sql
DECLARE @userId bigint = 123;

SELECT COUNT_BIG(*) AS cellCount,
       COUNT_BIG(CASE WHEN activityRank = 1 THEN 1 END) AS firstRankCellCount
FROM dbo.vUserGeographicActivity
WHERE userId = @userId AND roleCode = 'All';
```

Эти запросы не проверяют авторизацию API и не доказывают, что миграция применена на другом окружении.
