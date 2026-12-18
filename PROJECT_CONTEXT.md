# PassBy: карта проекта

Контекст составлен по ветке `development`; перед работой проверь текущую версию файлов. PassBy — учебный командный проект сервиса доставки: отправитель/заказчик размещает запрос, курьер может выполнить доставку. В модели предусмотрены заказы, взаимодействие, согласование сделки, участники, передача и получение посылки.

## Основные каталоги

- `Backend/PassByBack/` — ASP.NET Core API на .NET 9, EF Core и SQL Server. Точки входа: `Program.cs`, `Controllers/`, `Services/`, `Data/`, `Models/`, `DTO/`, `Authorization/`.
- `Database/` — создание схемы, ограничения, процедуры, права, миграции и SQL-аудит. В частности `PassBy_Migration_2026_12_14/` — Sprint 3–4, а `SyntheticData/` — создание тестового набора.
- `Mobile/` — отдельный React/Vite проект и Android-оболочка Capacitor. См. `Mobile/README.md`, `Mobile/src/App.jsx`, `Mobile/src/Orders.jsx` и `Mobile/android/`. Проверяй фактическое подключение каждой функции: README описывает демонстрационные заглушки и локальное состояние.
- `Web/` — отдельный тестовый React/Vite интерфейс: `Web/src/`, `Web/README.md`. README описывает интеграцию авторизации и ролей, а также демо-заглушки; актуальность подтверждай кодом.
- `Tests/` — SQL smoke-тесты, PowerShell-проверка верификации, архив и результаты тестирования. Даты и условия запуска в заголовках важны.
- `Docs/Deals.md` — документация более ранней реализации сделок; использовать для истории и поиска, не как доказательство актуального контракта.
- `docker-compose.dev.yml` — конфигурация разработки; внимательно проверь подключения перед запуском.

## Точки поиска

- Регистрация и вход: `Controllers/AuthController.cs`, `Services/AuthService.cs`, DTO в `DTO/Auth/`.
- Роли: `Controllers/RolesController.cs`, `Authorization/`.
- Верификация: `Controllers/VerificationController.cs`, `Services/Verification/`.
- Заказы курьера и поиск: `Controllers/DelivererOrdersController.cs`, `Controllers/DelivererOrderSearchController.cs`, `Services/DelivererOrderService.cs`.
- Сделки и доставка: `Controllers/DealsController.cs`, `Services/Deals/`; для актуального контракта сначала сверяй целевую БД и Sprint 3–4.
- Тестовые профили: [TEST_DATA.md](TEST_DATA.md). База и документация: [DATABASE_CONTEXT.md](DATABASE_CONTEXT.md).

## Сборка и запуск

В соответствующих каталогах в `package.json` определены `npm run dev` и `npm run build`. Для Android у `Mobile/` есть `npm run android:sync` и `npm run android:open`. Backend: проект `Backend/PassByBack/PassByBack.csproj`; например, `dotnet build Backend/PassByBack/PassByBack.csproj`. Это команды сборки, не свидетельство, что зависимости установлены или все интеграции работают.

Локальный Compose описан в `docker-compose.dev.yml`: он создаёт локальный контейнер SQL Server, но в просмотренной версии строка подключения API указывает на Azure SQL и требует переменную пароля. Не предполагай, что запуск полностью локальный. Не выполняй `down -v`: он удаляет том БД.
