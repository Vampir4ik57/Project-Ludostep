# Изменения backend

Существующие SQL-схемы уже содержат четыре параметра и ограничения, поэтому не изменены. Формат пола: Мужской / Женский.

## API
Все изменяющие запросы требуют CSRF. Сначала GET /api/users/csrf, сохранить cookie JSESSIONID и передать поле token ответа в заголовке, указанном в headerName (обычно X-CSRF-TOKEN). POST /api/users регистрирует, POST /api/users/login создаёт авторизованную сессию. После входа сохранить новую cookie и повторно получить CSRF. GET/PUT /api/users/{id}/parameters и GET /api/users/{id} доступны только владельцу. POST /api/users/logout с CSRF завершает сессию. Для HTTPS в production установить server.servlet.session.cookie.secure=true. При отдельном origin frontend потребуется явная настройка CORS и cookie; текущий вариант рассчитан на same-origin.

## Проверка
JDK 25 и доступ к Maven Central необходимы. Создать отдельную тестовую БД скриптом database/ludostep_test.sql (удаляет существующую тестовую БД!), установить DB_PASSWORD, выполнить в backend `./mvnw test` или `mvnw.cmd test`. Maven wrapper изменён на 3.9.9. Версия Spring Boot 4.2.0 сохранена из исходника; доступность зависимостей не подтверждена. В среде проверки только JDK 21, загрузка Maven не удалась, поэтому компиляция и тесты не подтверждены.
