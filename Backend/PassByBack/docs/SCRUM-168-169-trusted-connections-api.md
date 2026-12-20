# Доверенные связи (SCRUM-182, 183, 184, 192)

Все маршруты требуют `Authorization: Bearer <accessToken>`. Действующий пользователь определяется по токену. ID — положительные числа SQL BIGINT. Даты — UTC в ISO 8601. Телефоны и email не возвращаются.

* `POST /api/trusted-connections/requests`: тело `{"receiverUserId":42}`. Ответ 201 — объект запроса ниже. Для создания обе учётные записи должны соответствовать проверкам БД.
* `GET /api/trusted-connections/requests?direction=incoming` (или `outgoing`) — массив ожидающих запросов, упорядоченных БД от новых к старым.
* `POST /api/trusted-connections/requests/123/accept` и `POST /api/trusted-connections/requests/123/reject` — ответ 200 с объектом запроса. Ответить может только получатель.
* `GET /api/trusted-connections` — массив активных связей: `[{"userId":42,"connectionId":123,"connectedAtUtc":"2026-12-20T12:00:00Z","publicRoles":[{"roleCode":"Deliverer","givenName":"Ім'я","familyName":"Прізвище"}]}]`. Для профиля используйте `GET /api/users/42/public-profile?role=Deliverer`. Массив `publicRoles` пуст, если ни одна роль сейчас не доступна как публичный профиль. Имя может быть null. Дата связи может быть null при отсутствии данных.

Пример объекта запроса: `{"requestId":123,"initiatorUserId":41,"receiverUserId":42,"connectionCode":"Pending","requestSentAtUtc":"2026-12-20T12:00:00Z","connectionId":null,"connectionCreatedAtUtc":null}`. После принятия код `Active`, ID и дата связи заполнены; после отклонения код `Rejected`. `connectionCode` nullable при неконсистентном состоянии БД. Примеры ID условные.

`400` — неверные параметры или запрос самому себе; `401` — недействительный токен; `403` — аккаунт недоступен или не проходит проверки БД; `404` — запрос не найден либо текущий пользователь не является получателем; `409` — конфликт состояния (включая уже обработанный запрос и повторную связь). Неизвестные ошибки сервера не раскрывают SQL-детали. Пагинация не предусмотрена.

Используются `dbo.CreateTrustedConnectionRequest`, `dbo.RespondTrustedConnectionRequest`, `dbo.GetUserTrustedConnections`; для публичных ролей — `dbo.vUserPublicProfile` с `isAvailable = 1`. При ответе backend дополнительно проверяет получателя: по аудиту от 15 декабря процедура допускает отклонение отправителем. Переход и проверка актуального состояния выполняются процедурой атомарно. Определения и коды ошибок процедур взяты из аудита 15 декабря; проверенные на действующей БД сигнатуры и конкретные результаты тестов следует отличать от неподтверждённой внутренней логики.
