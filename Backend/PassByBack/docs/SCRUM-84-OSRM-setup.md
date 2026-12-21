# OSRM для PassBy

Backend использует конфигурацию `Routing:BaseUrl` для обращения к OSRM. Локально подготовлены графы Киева и Украины в `bin/scrum84-osrm`, исключённой из Git папке. Образ OSRM `v5.27.1`, автомобильный профиль, MLD. На графе Украины проверены оба направления поиска и детали пары 180/264 с Azure SQL. Настоящий OSRM размещён только локально.

## Локальный запуск на Windows

Нужны работающий Docker Desktop с Linux-контейнерами, доступ к сети и место для исходного файла и обработанного графа. Объём памяти и время подготовки зависят от карты. Для проверки конкретного города можно взять соответствующий регион, но маршруты за его пределами могут оказаться недоступны. Для всей Украины используется файл большего размера.

Откройте PowerShell и создайте отдельную папку. Все следующие команды выполняются в ней. Изображение OSRM следует закрепить конкретным проверенным тегом или digest перед командной эксплуатацией. Здесь для первого запуска используется `latest`.

```powershell
New-Item -ItemType Directory -Force -Path "$env:USERPROFILE\passby-osrm" | Out-Null
Set-Location "$env:USERPROFILE\passby-osrm"
Invoke-WebRequest -Uri 'https://download.geofabrik.de/europe/ukraine-latest.osm.pbf' -OutFile 'ukraine-latest.osm.pbf'
docker pull ghcr.io/project-osrm/osrm-backend:latest
docker run --rm -v "${PWD}:/data" ghcr.io/project-osrm/osrm-backend:latest osrm-extract -p /opt/car.lua /data/ukraine-latest.osm.pbf
docker run --rm -v "${PWD}:/data" ghcr.io/project-osrm/osrm-backend:latest osrm-partition /data/ukraine-latest.osrm
docker run --rm -v "${PWD}:/data" ghcr.io/project-osrm/osrm-backend:latest osrm-customize /data/ukraine-latest.osrm
docker run --rm --name passby-osrm -p 127.0.0.1:5001:5000 -v "${PWD}:/data:ro" ghcr.io/project-osrm/osrm-backend:latest osrm-routed --algorithm mld /data/ukraine-latest.osrm
```

Каждая команда подготовки должна завершиться успешно перед запуском следующей. При нехватке ресурсов выберите меньший регион на странице Geofabrik и замените имя файла во всех командах. OSRM создаёт несколько файлов с префиксом `ukraine-latest.osrm`, сохраняйте их вместе. Последняя команда занимает терминал. В другом PowerShell проверьте маршрут между двумя точками в области графа:

```powershell
Invoke-RestMethod 'http://127.0.0.1:5001/route/v1/driving/30.5234,50.4501;30.5410,50.4510?overview=false&steps=false'
```

При успехе ответ содержит `code` со значением `Ok`, а `routes[0].duration` задаёт секунды. В OSRM координаты передаются как долгота, широта. Базовый путь и путь через получение и доставку должны использовать один и тот же граф и профиль. Остановить контейнер можно командой `docker stop passby-osrm` в другом терминале. Повторно выполнять подготовку не нужно, пока граф не обновляется.

Для локального backend адрес будет `http://127.0.0.1:5001/`, если backend запускается непосредственно на той же машине. В PowerShell задайте `$env:Routing__BaseUrl='http://127.0.0.1:5001/'` в том же терминале перед запуском backend. Если backend работает в другом контейнере, нужно объединить контейнеры в Docker network и использовать имя контейнера и порт 5000. `localhost` внутри контейнера относится к самому контейнеру.

Сохранённый контейнер с графом Украины запускается командой `docker start passby-scrum84-osrm-ukraine`, останавливается `docker stop passby-scrum84-osrm-ukraine`. Отдельный контейнер `passby-scrum84-osrm` использует граф Киева и тот же порт, одновременно запускать оба нельзя. Радиус привязки по умолчанию — 1000 м для каждой точки. Для другого согласованного значения задайте положительное конечное число метров через `Routing__MaxSnapDistanceMeters`, например `$env:Routing__MaxSnapDistanceMeters='500'`. При некорректной конфигурации backend возвращает 503 `routing_not_configured`.

## Backend на Vercel

Vercel не имеет доступа к `localhost` компьютера разработчика. Нужен отдельный доступный из Vercel узел, например VM с Docker, обработанным графом и постоянно работающим OSRM. Разместите перед OSRM HTTPS-прокси с ограничением доступа и настройте сетевые правила. Открывать незащищённый порт маршрутизатора всему интернету не требуется. Адрес сервиса задаётся переменной `Routing__BaseUrl` в настройках окружения Vercel. Если прокси проверяет bearer-токен, задайте его через секрет `Routing__BearerToken`. Сам OSRM такую проверку не обеспечивает, её должен выполнять прокси. Учётные данные в URL запрещены клиентом. Секреты и точные координаты не записывайте в Git и журналы прокси.

После настройки потребуется проверить DNS, сертификат, доступность адреса именно из окружения backend, таймауты и покрытие графа. Региональный граф может не покрывать маршруты между областями. Не следует трактовать отсутствие покрытия как доказанную несовместимость заказов. Расположение сервиса, доступ, стоимость, ресурсы и мониторинг остаются задачей инфраструктуры. OSRM и графы на Vercel Container Runtime теоретически возможны, но ограничения ресурсов и холодные старты требуют отдельной проверки. Публичный демонстрационный сервер OSRM не предоставляет гарантии доступности.

Read-only проверка связанного проекта Vercel 21.12.2026 показала framework `container` и root directory `Backend/PassByBack`. План, фактические лимиты проекта, доступность удалённого OSRM и задержка в Vercel не подтверждены. Локальный запрос деталей 180 для заказа 264 через Azure SQL и OSRM 21.12.2026 занял 32,363 с. Один замер не является SLA или результатом замера в Vercel. По [текущей документации ограничений Vercel Functions](https://vercel.com/docs/functions/limitations) ограничения различаются по тарифу и настройкам, а для контейнера также действуют [правила Container Runtime](https://vercel.com/docs/functions/runtimes/container).

При заданном токене backend требует HTTPS для нелокального адреса. HTTP с токеном разрешён только на loopback для локальной разработки.

Источники: [OSRM и подготовка MLD](https://github.com/Project-OSRM/osrm-backend), [OSRM HTTP API](https://project-osrm.org/docs/v5.24.0/api/), [карта Украины Geofabrik](https://download.geofabrik.de/europe/ukraine.html), [Vercel Container Runtime](https://vercel.com/docs/functions/runtimes/container), [правила демонстрационного сервера OSRM](https://github.com/Project-OSRM/osrm-backend/wiki/Api-usage-policy).
