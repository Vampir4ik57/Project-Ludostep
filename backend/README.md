# LudoStep Backend

REST API приложения LudoStep на Java 25, Spring Boot и PostgreSQL. Поддерживаются регистрация, вход в аккаунт, просмотр своего профиля, получение и обновление физических параметров (рост, вес, дата рождения, пол), выход из аккаунта.

## 1. Требования

- JDK 25;
- PostgreSQL 17;
- Maven или Maven Wrapper из проекта;
- IntelliJ IDEA (необязательно).

Команды ниже приведены для **Windows PowerShell**. Выполняйте Maven-команды из каталога `backend`.

## 2. Подготовка базы данных

1. Установите и запустите PostgreSQL.
2. Создайте базу `ludostep` и выполните скрипт `database/ludostep.sql` из корня проекта.
3. Перед запуском приложения установите переменную окружения с паролем пользователя PostgreSQL `postgres`:

```powershell
$env:DB_PASSWORD="ваш_пароль"
```

Переменная действует в текущем окне PowerShell. Если запускаете приложение через конфигурацию IntelliJ IDEA, укажите `DB_PASSWORD` в **Run → Edit Configurations → Environment variables**.

**Внимание:** перед повторным выполнением SQL-скриптов проверьте их содержимое. Скрипты инициализации могут пересоздавать базу и удалять имеющиеся данные.

## 3. Запуск

```powershell
cd backend
.\mvnw.cmd spring-boot:run
```

Адрес API: `http://localhost:8080`.

При открытии проекта в IntelliJ IDEA импортируйте `backend/pom.xml` как Maven-проект, установите JDK 25 и при необходимости нажмите **Reload All Maven Projects** в окне Maven. Зависимости скачиваются Maven автоматически при наличии доступа к интернету и выключенном Offline Mode.

## 4. Правила использования API

Все тела запросов с данными передаются в формате JSON с заголовком `Content-Type: application/json`. Даты задаются в формате `YYYY-MM-DD`.

### 4.1. Регистрация

`POST /api/users` — доступен без авторизации.

```json
{
  "username": "newuser",
  "email": "newuser@example.com",
  "password": "password123",
  "birthDate": "2002-05-15",
  "gender": "Мужской"
}
```

| Поле | Обязательное | Правила |
|---|---|---|
| `username` | Да | От 3 до 50 символов; буквы, цифры, точка, дефис или подчёркивание; уникальный логин |
| `displayName` | Нет | Не более 50 символов; необязательное отображаемое имя, не уникальное |
| `email` | Да | Корректный адрес, не более 254 символов; уникальный email |
| `password` | Да | От 8 до 72 символов и не более 72 байт UTF-8 |
| `birthDate` | Нет | Дата в прошлом, `YYYY-MM-DD` |
| `gender` | Нет | Только `Мужской` или `Женский` |

Успех: **201 Created**, заголовок `Location: /api/users/{id}` и JSON с данными пользователя. Пароль в ответ не включается, в базе хранится BCrypt-хеш. Username и email перед сохранением приводятся к нижнему регистру. Если `displayName` не передан, приложение показывает `username` как имя по умолчанию.

### 4.2. Вход в аккаунт

`POST /api/users/login` — доступен без авторизации.

```json
{
  "identifier": "newuser",
  "password": "password123"
}
```

В `identifier` можно передать email или username. Поле `email` также принимается как совместимый псевдоним для старых клиентов.

При успешном входе возвращается **200 OK** с профилем пользователя. Сервер устанавливает HTTP-сессию: клиент должен сохранять и отправлять cookie сессии (`JSESSIONID`) при следующих запросах. Неверные учётные данные приводят к **401 Unauthorized**.

**Важно:** для входа используется сессия, а не JWT или Bearer-токен. Не передавайте пароль в URL и не храните его в клиентских логах.

### 4.3. Просмотр своего профиля

`GET /api/users/{id}` — требуется авторизация.

Пример: `GET http://localhost:8080/api/users/1`.

Вместо `{id}` указывайте идентификатор пользователя, полученный при регистрации или входе. Можно запрашивать **только собственный** профиль: идентификатор должен соответствовать текущей сессии. Успех: **200 OK**. Если пользователь не найден — **404 Not Found**; при попытке доступа к чужому профилю — **403 Forbidden**.

Пример полей ответа: `id`, `username`, `displayName`, `email`, `birthDate`, `gender`, `dateRegistration`. Если `displayName` равен `null`, мобильный клиент использует `username`.

### 4.4. Получение физических параметров

`GET /api/users/{id}/parameters` — требуется авторизация владельца.

Успех: **200 OK**. Пример ответа:

```json
{
  "heightCm": 175.5,
  "weightKg": 70.25,
  "birthDate": "2002-05-15",
  "gender": "Мужской"
}
```

До первого заполнения некоторые поля могут быть `null`.

### 4.5. Обновление физических параметров

`PUT /api/users/{id}/parameters` — требуется авторизация владельца **и CSRF-токен**.

```json
{
  "heightCm": 175.5,
  "weightKg": 70.25,
  "birthDate": "2002-05-15",
  "gender": "Мужской"
}
```

Все четыре поля обязательны при обновлении:

| Поле | Правила |
|---|---|
| `heightCm` | Положительное число, до 3 цифр до запятой и до 2 после; сантиметры |
| `weightKg` | Положительное число, до 3 цифр до запятой и до 2 после; килограммы |
| `birthDate` | Дата строго в прошлом |
| `gender` | Строго `Мужской` или `Женский` (с учётом регистра) |

Успех: **200 OK** и обновлённые параметры. Для частичного изменения используйте сначала GET, затем отправьте все четыре значения в PUT с нужным изменением: отдельного PATCH-метода нет.

### 4.6. CSRF-защита и работа с cookie

Для запросов, изменяющих состояние (`POST`, `PUT`, а также выход через `POST`), Spring Security проверяет CSRF-токен. Это касается и публичных методов регистрации и входа.

Порядок действий для клиента:

1. Выполните `GET /api/users/csrf`, сохраняя cookie, выданные сервером.
2. Из JSON-ответа возьмите `token` и `headerName` (обычно `X-CSRF-TOKEN`).
3. При отправке изменяющего запроса передайте токен в заголовке с именем `headerName` и приложите cookie той же сессии.
4. После успешного входа **запросите CSRF-токен заново**, поскольку сессия и токен могут обновиться.

Пример работы в PowerShell:

```powershell
$base = "http://localhost:8080"
$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$csrf = Invoke-RestMethod -Uri "$base/api/users/csrf" -WebSession $session
$headers = @{ $csrf.headerName = $csrf.token }

$login = @{ email = "newuser@example.com"; password = "password123" } | ConvertTo-Json
Invoke-RestMethod -Uri "$base/api/users/login" -Method Post -WebSession $session -Headers $headers -ContentType "application/json" -Body $login

# После входа получаем актуальный токен.
$csrf = Invoke-RestMethod -Uri "$base/api/users/csrf" -WebSession $session
$headers = @{ $csrf.headerName = $csrf.token }

$params = @{
    heightCm = 175.5
    weightKg = 70.25
    birthDate = "2002-05-15"
    gender = "Мужской"
} | ConvertTo-Json

Invoke-RestMethod -Uri "$base/api/users/1/parameters" -Method Put -WebSession $session -Headers $headers -ContentType "application/json" -Body $params
```

Замените `1` на собственный ID. Для регистрации используйте аналогичный `POST /api/users` с предварительно полученным CSRF-токеном.

### 4.7. Выход

`POST /api/users/logout` — завершает сессию. Передайте cookie текущей сессии и CSRF-токен. При успехе сервер возвращает **204 No Content**. После выхода для защищённых методов потребуется новый вход.

## 5. Коды ответов

| Код | Значение |
|---|---|
| `200 OK` | Успешное получение данных, вход или обновление |
| `201 Created` | Пользователь зарегистрирован |
| `204 No Content` | Выход выполнен |
| `400 Bad Request` | Некорректный JSON или нарушение правил валидации |
| `401 Unauthorized` | Не выполнен вход или неверны учётные данные |
| `403 Forbidden` | Доступ к чужим данным запрещён либо отсутствует/некорректен CSRF-токен |
| `404 Not Found` | Пользователь не найден |
| `409 Conflict` | Имя пользователя или email уже заняты либо нарушено ограничение БД |

Ошибки валидации и конфликты обычно возвращают JSON с полем `message`, например:

```json
{ "message": "Email is already registered" }
```

## 6. Тестирование

Для интеграционных тестов нужна отдельная база `ludostep_test`. Создайте её и выполните `database/ludostep_test.sql`; настройки подключения находятся в `backend/src/test/resources/application-test.properties`.

Из каталога `backend`:

```powershell
.\mvnw.cmd clean test
```

Для запуска только тестов контроллера:

```powershell
.\mvnw.cmd "-Dtest=UserControllerTest" test
```

Не запускайте тестовый SQL-скрипт на рабочей базе. Если тесты не стартуют, проверьте JDK 25, `DB_PASSWORD`, доступность PostgreSQL и настройки Spring Security в тестовом контексте.
