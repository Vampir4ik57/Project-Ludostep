# LudoStep

LudoStep — мобильная игра-путешествие, в которой реальные шаги пользователя превращаются в продвижение по маршрутам, выполнение заданий и игровые награды.

## Структура репозитория

- `mobile/` — Flutter-приложение для Android и iOS.
- `backend/` — REST API на Java 25 и Spring Boot 4.2.0.
- `database/` — схема PostgreSQL, bootstrap-скрипты и SQL-миграции.
- `frontend/` — вспомогательные веб-ресурсы проекта.

## Быстрый запуск через Docker

Docker Compose поднимает Backend и PostgreSQL 18. Flutter-приложение запускается отдельно через Flutter SDK.

```powershell
Copy-Item .env.example .env
notepad .env
# Укажите свой POSTGRES_PASSWORD

docker compose config --quiet
docker compose up --build -d
docker compose ps
docker compose logs -f backend
```

API по умолчанию доступен на `http://localhost:8080`. PostgreSQL опубликован на `localhost:5433`, чтобы не конфликтовать с локальной установкой PostgreSQL на Windows. Backend внутри Docker подключается к сервису `db:5432`.

Подробная инструкция по запуску, подключению телефона, backup/restore и миграциям находится в [DOCKER.md](DOCKER.md).

## Локальный запуск без Docker

См. [backend/README.md](backend/README.md), [mobile/README.md](mobile/README.md) и [database/README.md](database/README.md).

## Важное о данных

- Для новой Docker-БД текущая схема и миграции по V19 создаются из `database/ludostep.sql` и `database/ludostep_test.sql` только при первом запуске пустого Docker volume.
- Эти SQL-файлы пересоздают базы. Не запускайте их вручную на существующей БД.
- `docker compose down` сохраняет named volumes. `docker compose down -v` удаляет БД и файлы аватаров.
- Не храните реальные пароли в Git. Используйте локальный `.env`, который исключён через `.gitignore`.
