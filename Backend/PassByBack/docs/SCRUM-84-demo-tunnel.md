# Демонстрация поиска через локальный OSRM

Вариант использует ngrok HTTPS Agent Endpoint с Traffic Policy и существующую передачу `Authorization: Bearer` в backend. Сам OSRM оставляйте на `127.0.0.1:5001`. Публичный endpoint и настройки Vercel созданы с разрешения владельца. Политика проверена на действующем endpoint, а повторно созданную политику нужно проверять отдельно до использования.

## Состояние после настройки

21.12.2026 подтверждён тариф ngrok Free, отсутствие активных endpoint и использование 0 Б из 1 ГБ до запуска. Туннель запущен с Traffic Policy и локальной инспекцией `--inspect=false`. Проверены ответы 401 без токена и с неверным токеном, а также 200 с настоящим маршрутом OSRM при правильном токене. Отдельно проверен стандартный .NET HttpClient. Traffic Inspector показывал предложение включить полный захват, то есть он не был включён во время проверки.

В production-окружение связанного проекта Vercel добавлены `Routing__BaseUrl` и `Routing__BearerToken`, последний имеет тип Sensitive. Новое развёртывание не создавалось, поэтому старый production эти значения ещё не использует. Текущий код поиска остаётся незакоммиченным. Vercel → ngrok → OSRM не проверен и не считается готовым.

Проверка локального backend через ngrok, настоящий OSRM и Azure SQL для деталей курьера 180 с собственным заказом 264 вернула HTTP 200 за 39,762 с. Это не запрос через Vercel. При проверке с PowerShell нужно указать небраузерный User-Agent: иначе бесплатный ngrok может вернуть предупредительную страницу вместо ответа API. Стандартный .NET HttpClient проверен отдельно и получил ожидаемые 401 без токена и 200 с ним.

Процесс туннеля и пути к его локальным защищённым временным файлам указаны в `%TEMP%\passby-osrm-ngrok-session.json`. Сам секрет находится только в отдельном защищённом временном файле и в Sensitive-переменной Vercel. Не публикуйте содержимое политики или секретного файла. Запуск новой сессии с новым токеном потребует обновления переменной Vercel и нового развёртывания.

## В день показа

1. Включите компьютер и Docker Desktop. Запустите `docker start passby-scrum84-osrm-ukraine`, если контейнер остановлен. Убедитесь, что порт 5001 занят именно OSRM. Подготовленный граф Украины лежит в `bin/scrum84-osrm`, вне Git.
2. Убедитесь, что в настройках ngrok Traffic Inspector не включён полный захват запросов и заголовков. `--inspect=false` ниже отключает локальную инспекцию агента, но не гарантирует настройки облачного Traffic Inspector. Не используйте полный захват для координат или Bearer-токенов.
3. После отдельного разрешения создайте случайный токен и политику в одной PowerShell-сессии. Значение токена не выводится. Временный файл вне Git содержит секрет и доступен владельцу Windows-профиля. Не отправляйте его и не добавляйте в Git.

```powershell
$bytes = [byte[]]::new(32)
[System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
$routingSecret = [Convert]::ToHexString($bytes).ToLowerInvariant()
$condition = "!('authorization' in req.headers) || req.headers['authorization'] != ['Bearer $routingSecret'] || req.method != 'GET'"
$policy = @{ on_http_request = @(
    @{ expressions = @($condition); actions = @(@{ type = 'custom-response'; config = @{ status_code = 401; body = 'Unauthorized' } }) },
    @{ actions = @(@{ type = 'remove-headers'; config = @{ headers = @('authorization') } }) }
) }
$policyFile = Join-Path $env:TEMP ('passby-osrm-' + [guid]::NewGuid().ToString('N') + '.json')
$policy | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $policyFile -Encoding utf8 -NoNewline
$acl = Get-Acl -LiteralPath $policyFile
$acl.SetAccessRuleProtection($true, $false)
$rule = [System.Security.AccessControl.FileSystemAccessRule]::new([System.Security.Principal.WindowsIdentity]::GetCurrent().User, 'FullControl', 'Allow')
$acl.AddAccessRule($rule)
Set-Acl -LiteralPath $policyFile -AclObject $acl
```

4. В той же PowerShell-сессии после разрешения запустите туннель с политикой. Установленный ngrok уже имеет настроенный токен агента. Запуск создаёт публичный адрес, но политика должна отклонять запросы без секрета. При ошибке загрузки политики не запускайте туннель без неё.

```powershell
$ngrokProcess = Start-Process -FilePath (Get-Command ngrok).Source -WindowStyle Hidden -PassThru -ArgumentList @('http','http://127.0.0.1:5001',"--traffic-policy-file=`"$policyFile`"",'--inspect=false','--log=false')
```

После запуска получите HTTPS-адрес через `http://127.0.0.1:4040/api/tunnels`, выбрав туннель к `http://127.0.0.1:5001`. Не считайте готовность туннеля доказанной только по наличию адреса. Проверки ниже выполняйте из этой же PowerShell-сессии. `$tunnelUrl` — полученный HTTPS-адрес без завершающего слеша.

```powershell
$route = '/route/v1/driving/30.541,50.471;30.582,50.542?overview=false&steps=false&radiuses=1000;1000'
$without = Invoke-WebRequest -Uri ($tunnelUrl + $route) -UserAgent 'PassBy-OSRM-Probe/1.0' -SkipHttpErrorCheck
$wrong = Invoke-WebRequest -Uri ($tunnelUrl + $route) -UserAgent 'PassBy-OSRM-Probe/1.0' -Headers @{ Authorization = 'Bearer invalid' } -SkipHttpErrorCheck
if ($without.StatusCode -ne 401 -or $wrong.StatusCode -ne 401) { throw 'Туннель не отклонил неавторизованный запрос. Остановите его.' }
$ok = Invoke-RestMethod -Uri ($tunnelUrl + $route) -UserAgent 'PassBy-OSRM-Probe/1.0' -Headers @{ Authorization = "Bearer $routingSecret" }
if ($ok.code -ne 'Ok') { throw 'OSRM не подтвердил маршрут через туннель.' }
```

Если любая отрицательная проверка не дала 401, сразу остановите процесс `$ngrokProcess` и не сохраняйте адрес в Vercel. Если вместо JSON возвращается HTML или политика не работает, остановите туннель и разберите ошибку. Не передавайте реальный токен в URL, аргументах процесса или журнале.

5. После отдельного разрешения настройте в нужном окружении проекта Vercel `Routing__BaseUrl` равным HTTPS-адресу туннеля, `Routing__BearerToken` — сгенерированному токену как Sensitive. Для ручной вставки можно выполнить `Set-Clipboard -Value $routingSecret`, вставить значение в закрытое поле и затем очистить буфер обмена. При необходимости `Routing__MaxSnapDistanceMeters` равен `1000`, это уже значение по умолчанию. Изменения переменных применяются к новому развёртыванию, существующее продолжает использовать прежние значения.
6. После отдельной команды владельца необходимо включить текущий незакоммиченный backend в выбранный Git-коммит и развернуть его. Production развёрнут из `1cefc32`, который не является предком текущего HEAD. Стороны расходятся на 10 и 3 коммита от общего предка, поэтому сначала сравните изменения и выберите ветку публикации. Production не содержит текущую незакоммиченную реализацию. Commit, push, merge и развёртывание не выполняются автоматически.
7. Затем проверьте из Postman оба поиска и детали по примерам `docs/SCRUM-84-search-api.md`. Настоящая проверка считается пройденной только после ответа развёрнутого backend через туннель. Read-only API Vercel показал `functionTimeout=300` секунд и Fluid Compute у текущего production-развёртывания на плане Hobby. Новое развёртывание может иметь другую конфигурацию. Перед показом проверьте Vercel Dashboard → Settings → Functions → Function Max Duration и полный запрос. Этот лимит не гарантирует, что поиск завершится вовремя, поскольку у backend и туннеля могут быть другие таймауты.

Компьютер, Docker Desktop, контейнер OSRM, соединение с интернетом и процесс ngrok должны оставаться включёнными. У ngrok Free назначенный аккаунту dev-домен обычно сохраняется после перезапуска агента, но фактический адрес и план нужно проверить. Если адрес изменился, обновите `Routing__BaseUrl` и создайте новое развёртывание.

Для текущей сессии из новой PowerShell её параметры можно прочитать без вывода секрета. Остановка ngrok не требует удаления графа или настройки Vercel:

```powershell
$manifest = Join-Path $env:TEMP 'passby-osrm-ngrok-session.json'
$session = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
$process = Get-Process -Id $session.pid -ErrorAction SilentlyContinue
if ($process -and $process.ProcessName -eq 'ngrok') { Stop-Process -Id $session.pid }
```

Чтобы снова использовать текущий секрет и политику, после остановки предыдущего процесса и запуска OSRM выполните следующие команды. Если PID уже занят другим процессом или адрес туннеля изменился, не перезаписывайте состояние вслепую. Проверку 401/200 выше нужно повторить перед показом.

```powershell
$manifest = Join-Path $env:TEMP 'passby-osrm-ngrok-session.json'
$session = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
if (Get-Process -Id $session.pid -ErrorAction SilentlyContinue) { throw 'PID уже занят. Проверьте состояние процесса.' }
$process = Start-Process -FilePath (Get-Command ngrok).Source -WindowStyle Hidden -PassThru -ArgumentList @('http','http://127.0.0.1:5001',"--traffic-policy-file=`"$($session.policyFile)`"",'--inspect=false','--log=false')
$session.pid = $process.Id
[IO.File]::WriteAllText($manifest, ($session | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
```

Для проверок в новой сессии получите адрес из `$session.url`, а секрет считайте из `$session.secretFile` в переменную `$routingSecret`. Не выводите эту переменную. После остановки на время показа оставьте файлы на месте, иначе повторное использование текущего секрета станет невозможно.

После окончания демонстрации остановите процесс из манифеста, убедитесь, что публичный адрес недоступен, и удалите только файлы, названные в `$session.policyFile`, `$session.secretFile`, а затем сам `$manifest`. Графы не удаляйте. Контейнер можно остановить командой `docker stop passby-scrum84-osrm-ukraine`. Отзовите или замените секрет Vercel перед следующим использованием.

Источники: [ngrok Traffic Policy](https://ngrok.com/docs/gateway/endpoints/http), [переменные заголовков](https://ngrok.com/docs/gateway/traffic-policy/variables/req), [удаление заголовков](https://ngrok.com/docs/gateway/traffic-policy/actions/remove-headers), [данные Traffic Inspector](https://ngrok.com/docs/gateway/security-dev-productivity/what-data-ngrok-can-see), [лимиты бесплатного плана](https://ngrok.com/docs/pricing-limits/free-plan-limits), [переменные Vercel](https://vercel.com/docs/environment-variables).
