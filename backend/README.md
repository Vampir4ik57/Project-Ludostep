# LudoStep Backend

Backend приложения LudoStep. Реализован на Java и Spring Boot. Предоставляет REST API для взаимодействия с PostgreSQL.

## 1. Требования

Для запуска необходимы:

- Java 25;
- PostgreSQL 17;
- Maven (можно использовать Maven Wrapper, который находится в проекте).

## 2. Настройка базы данных

Backend подключается к базе данных `ludostep`.

Перед запуском необходимо:
1. Установить PostgreSQL.
2. Создать базу данных `ludostep` и выполнить SQL-скрипт из `database/ludostep.sql`.
3. Указать пароль пользователя PostgreSQL через переменную окружения `DB_PASSWORD`.

Для Windows PowerShell:

```powershell
$env:DB_PASSWORD="ваш_пароль"
```

## 3. Запуск приложения

Перейти в каталог `backend` и выполнить:

```powershell
.\mvnw.cmd spring-boot:run
```

После успешного запуска сервер будет доступен по адресу:

`http://localhost:8080`

## 4. REST API

Все запросы принимают и возвращают данные в формате JSON.

### 4.1. Регистрация пользователя

**POST** `/api/users`

Создаёт нового пользователя.

Пример запроса:

```json
{
  "username": "New User",
  "email": "newuser@example.com",
  "password": "password123",
  "birthDate": "2002-05-15",
  "gender": "male"
}
```

Поля запроса:

| Поле | Тип | Обязательное | Ограничения |
|---|---|---|---|
| username | String | Да | До 50 символов |
| email | String | Да | Корректный email, до 254 символов |
| password | String | Да | От 8 до 72 символов |
| birthDate | Date | Нет | Формат YYYY-MM-DD |
| gender | String | Нет | До 20 символов |

Успешный ответ: **201 Created**.

Пример ответа:

```json
{
  "id": 1,
  "username": "New User",
  "email": "newuser@example.com",
  "birthDate": "2002-05-15",
  "gender": "male",
  "dateRegistration": "2026-11-22T10:51:08.878841Z"
}
```

Пароль не возвращается в ответе. В базе данных он хранится в виде BCrypt-хеша.

### 4.2. Получение пользователя

**GET** `/api/users/{id}`

Возвращает информацию о пользователе по его идентификатору.

Пример запроса:

`GET http://localhost:8080/api/users/1`

Успешный ответ: **200 OK**.

Возвращается объект пользователя в формате, аналогичном ответу регистрации.

Если пользователь не найден, возвращается **404 Not Found**.

## 5. Обработка ошибок

| HTTP-код | Описание |
|---|---|
| 400 Bad Request | Некорректные или отсутствующие данные запроса |
| 404 Not Found | Пользователь не найден |
| 409 Conflict | Имя пользователя или email уже заняты |

Пример ответа с ошибкой:

```json
{
  "message": "Email is already registered"
}
```

## 6. Запуск тестов

Для запуска автоматических тестов:

```powershell
.\mvnw.cmd clean test
```

Для тестирования используется отдельная база данных `ludostep_test`, поэтому перед запуском тестов необходимо создать её и выполнить SQL-скрипт `database/ludostep_test.sql`.

Тестовое подключение настраивается в `src/test/resources/application-test.properties`.