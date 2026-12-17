# LudoStep: запуск через Docker

Этот файл описывает локальное окружение разработки LudoStep на Docker Desktop / Docker Compose.
Docker используется для **Spring Boot Backend и PostgreSQL**. Flutter-приложение по-прежнему собирается и устанавливается через Flutter SDK.

## 1. Что потребуется

- Docker Desktop для Windows с Linux containers и работающим Docker Compose v2;
- PowerShell;
- свободные порты `8080` и `5433` на компьютере (их можно изменить в `.env`).

Проверка:

```powershell
docker --version
docker compose version
```

## 2. Первоначальная настройка

Все команды выполняются из корня репозитория — каталога, где находятся `docker-compose.yml`, `backend/`, `mobile/` и `database/`.

Скопируйте пример переменных окружения:

```powershell
Copy-Item .env.example .env
notepad .env
```

В `.env` обязательно замените `POSTGRES_PASSWORD` на собственный длинный пароль. Не отправляйте настоящий `.env` в Git и не передавайте пароль в переписке.

По умолчанию PostgreSQL опубликован на `127.0.0.1:5433`, чтобы не конфликтовать с уже установленным в Windows PostgreSQL на порту `5432`. Внутри Docker-сети Backend подключается к `db:5432`; менять этот адрес на `localhost` нельзя.

Проверьте конфигурацию Compose:

```powershell
docker compose config --quiet
```

## 3. Запуск Backend и PostgreSQL

Перед стартом остановите Backend, запущенный отдельно через IntelliJ IDEA или `mvnw`, чтобы порт `8080` был свободен.

```powershell
docker compose up --build -d
```

Посмотреть состояние контейнеров:

```powershell
docker compose ps
```

Посмотреть логи Backend:

```powershell
docker compose logs -f backend
```

Проверить API локально:

```powershell
Invoke-RestMethod http://localhost:8080/api/users/csrf
```

У Backend есть Docker healthcheck по уже существующему публичному endpoint `/api/users/csrf`. PostgreSQL проверяется через `pg_isready`; Compose запускает Backend только после успешной проверки БД.

## 4. Что создаётся автоматически в PostgreSQL

При **первом запуске на новом пустом Docker volume** контейнер PostgreSQL выполняет:

- `database/ludostep.sql` — создаёт `ludostep`;
- `database/ludostep_test.sql` — создаёт `ludostep_test`.

В этих bootstrap-файлах уже содержатся базовая схема и SQL-изменения вплоть до V19, включая таблицы Spring Session, основной маршрут и поле `distance_cm` для шага 65 см. Поэтому для совершенно новой Docker-БД отдельно запускать V17, V18 или V19 не нужно.

**Важно:** файлы `ludostep.sql` и `ludostep_test.sql` пересоздают соответствующие базы. Docker запускает их автоматически только при инициализации пустого `postgres_data`. Не запускайте эти файлы вручную на существующей рабочей базе.

Последующие миграции из `database/migrations/` применяются вручную и по порядку, к нужной базе, с резервной копией. Init-скрипты не исполняются повторно на уже созданном volume.

Пример применения будущей миграции через Docker (замените имя на фактическое):

```powershell
docker compose cp .\database\migrations\V20__example.sql db:/tmp/V20.sql
docker compose exec db psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f /tmp/V20.sql
```

Если в `.env` задано другое имя пользователя БД, вместо `postgres` используйте значение `POSTGRES_USER`.

## 5. Подключение Flutter-приложения

Flutter не запускается в контейнере. Он обращается к опубликованному порту Backend на компьютере.

### Android-эмулятор

В текущем `ServerConfig` адрес по умолчанию для эмулятора — `http://10.0.2.2:8080`. После запуска Compose можно запускать приложение обычным способом:

```powershell
cd mobile
flutter run
```

### Реальный Android-телефон по USB

Убедитесь, что телефон подключён и виден в `adb devices`. Затем выполните:

```powershell
adb reverse tcp:8080 tcp:8080
cd mobile
flutter run -d ИД_ТЕЛЕФОНА --dart-define=LUDOSTEP_API_URL=http://127.0.0.1:8080
```

Вместо `ИД_ТЕЛЕФОНА` укажите идентификатор из `adb devices`. Если в приложении ранее сохранён другой адрес сервера, измените его в окне настройки сервера на `http://127.0.0.1:8080`.

### Реальный телефон по Wi-Fi

1. Установите в `.env` `BACKEND_BIND_ADDRESS=0.0.0.0`.
2. Перезапустите сервисы: `docker compose up -d`.
3. Узнайте LAN IPv4 компьютера через `ipconfig`.
4. Убедитесь, что Windows Firewall разрешает входящие подключения к TCP `8080` из вашей локальной сети.
5. В настройках сервера в приложении укажите `http://IP_КОМПЬЮТЕРА:8080`.

Не публикуйте PostgreSQL наружу: `DB_BIND_ADDRESS` оставляйте `127.0.0.1`. Не открывайте порт Backend в интернет без HTTPS, обратного прокси и отдельной production-настройки безопасности.

## 6. Данные и резервные копии

Compose использует два отдельных именованных volume:

- `postgres_data` — база данных;
- `avatar_data` — загруженные пользователями аватары.

Обычная остановка не удаляет данные:

```powershell
docker compose down
```

Повторный запуск:

```powershell
docker compose up -d
```

**Не используйте `docker compose down -v`, если хотите сохранить данные.** Флаг `-v` удалит volumes с БД и файлами аватаров.

### Создать backup базы из контейнера

```powershell
docker compose exec db pg_dump -U postgres -d ludostep -Fc -f /tmp/ludostep.dump
docker compose cp db:/tmp/ludostep.dump .\ludostep-docker-backup.dump
```

При необходимости отдельно сохраните тестовую БД, заменив `ludostep` на `ludostep_test` и имя backup-файла.

### Перенос существующей локальной БД PostgreSQL в Docker

Docker **не подключается автоматически** к вашему установленному в Windows PostgreSQL. Чтобы перенести существующие аккаунты, балансы, маршруты и историю:

1. Остановите Backend, работающий с локальной БД.
2. Сделайте backup локальной БД до запуска Docker PostgreSQL:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\pg_dump.exe" -h localhost -p 5432 -U postgres -d ludostep -F c -f ".\ludostep-before-docker.dump"
```

3. Создайте Docker PostgreSQL, не запуская пока Backend:

```powershell
docker compose up -d db
```

4. Скопируйте backup в контейнер и восстановите его в `ludostep`:

```powershell
docker compose cp .\ludostep-before-docker.dump db:/tmp/ludostep-before-docker.dump
docker compose exec db pg_restore -U postgres -d ludostep --clean --if-exists --no-owner --no-acl /tmp/ludostep-before-docker.dump
```

5. Запустите Backend:

```powershell
docker compose up --build -d backend
```

Команда `pg_restore --clean` заменяет объекты целевой базы `ludostep`. Используйте её только для пустой/предназначенной под замену Docker-БД и только после проверки backup. Исходная Windows-БД при этом не изменяется.

Если в локальной БД есть загруженные изображения профилей, их файлы также нужно перенести в `avatar_data`. Самих файлов нет в SQL backup: БД хранит только ключи файлов.

## 7. Запуск backend-тестов на Docker PostgreSQL из Windows

Тесты используют `ludostep_test`. Если Docker PostgreSQL опубликован на `5433`, из `backend` можно запустить:

```powershell
$env:DB_PASSWORD = "пароль_из_.env"
$env:SPRING_DATASOURCE_URL = "jdbc:postgresql://localhost:5433/ludostep_test"
$env:SPRING_DATASOURCE_USERNAME = "postgres"
.\mvnw.cmd clean test
```

После тестирования очистите временные переменные текущего окна PowerShell:

```powershell
Remove-Item Env:SPRING_DATASOURCE_URL -ErrorAction SilentlyContinue
Remove-Item Env:SPRING_DATASOURCE_USERNAME -ErrorAction SilentlyContinue
Remove-Item Env:DB_PASSWORD -ErrorAction SilentlyContinue
```

Не направляйте интеграционные тесты на `ludostep`: тесты могут создавать, менять и удалять записи.

## 8. Полезные команды

```powershell
# Состояние и health контейнеров
docker compose ps

# Логи обоих сервисов
docker compose logs -f

# Пересобрать только Backend
docker compose up --build -d backend

# Перезапустить Backend
docker compose restart backend

# Остановить контейнеры, сохранив данные
docker compose down
```

## 9. Устройство Docker-настройки

- `backend/Dockerfile` — multi-stage сборка Java 25 и минимальный runtime JRE;
- `backend/.dockerignore` — исключает локальные сборочные результаты и секреты из build context;
- `docker-compose.yml` — Backend, PostgreSQL 18, healthchecks, порты и volumes;
- `.env.example` — шаблон параметров локального окружения;
- `postgres_data` — постоянная БД;
- `avatar_data` — постоянное хранилище аватаров.

PostgreSQL 18 использует новый каталог данных `/var/lib/postgresql/18/docker`; поэтому volume намеренно подключён к `/var/lib/postgresql`, а не к старому `/var/lib/postgresql/data`. Подробнее: [официальная документация Docker Official Image для PostgreSQL](https://github.com/docker-library/docs/blob/master/postgres/content.md).
