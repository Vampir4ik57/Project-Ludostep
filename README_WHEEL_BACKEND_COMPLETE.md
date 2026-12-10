# Ludo-Step — полная реализация колеса приключений

Этот пакет добавляет серверную механику колеса, историю вращений, выдачу наград, коллекцию косметики и выбор оформления профиля. Flutter-клиент уже подключён к этим endpoint-ам: он отправляет `operationId`, получает готовый результат от сервера, а затем только анимирует диск к выпавшему сектору.

## 1. Зафиксированные правила

### Стоимость

- Цена одного вращения берётся из `wheels.spin_cost`.
- Начальная цена в миграции — **100 ОО**.
- ОО — это существующий баланс `resources.amount`; отдельная валюта не создаётся.
- Списание проходит через существующий `ResourceService` и попадает в `resource_transactions`.

### Вероятности категорий

| Категория | Код | Шанс |
|---|---|---:|
| Очки обмена | `resource` | 25% |
| Модификатор ×1,5 | `multiplier_15` | 16% |
| Модификатор ×2 | `multiplier_20` | 10% |
| Заморозка серии | `streak_freeze` | 14% |
| Рамка профиля | `profile_frame` | 15% |
| Фон профиля | `profile_background` | 10% |
| Титул | `title` | 5% |
| Маршрут-заглушка | `route` | 5% |

### Редкость и выплата ОО

Для наград, у которых есть уровни редкости, сервер независимо выбирает редкость:

| Редкость | Шанс | Выплата ОО от цены вращения |
|---|---:|---:|
| Обычная | 40% | 50% |
| Редкая | 30% | 100% |
| Эпическая | 20% | 150% |
| Легендарная | 10% | 200% |

При цене 100 ОО ресурсная награда составляет соответственно 50, 100, 150 или 200 ОО. Значения рассчитываются от фактической `spin_cost`, а не зашиты в баланс.

Заморозка серии — фиксированный предмет в уже существующей экономике. За одно вращение добавляется одна заморозка; в каталоге она имеет редкость «Редкая». Поэтому для неё сервер не показывает случайную редкость, которой нет в самом инвентаре.

### Модификаторы

За вращение выдаётся **ровно один** предмет-модификатор, не пачка. Редкость определяет длительность:

| Модификатор | Обычная | Редкая | Эпическая | Легендарная |
|---|---:|---:|---:|---:|
| ×1,5 | 1 день | 2 дня | 3 дня | 3 дня |
| ×2 | 1 день | 1 день | 2 дня | 3 дня |

Длительности не превышают ограничение текущей схемы V6: от 1 до 3 дней. Выдача использует существующие `bonuses` и `user_bonuses`, поэтому предметы отображаются в текущем инвентаре бонусов и активируются существующей системой.

### Косметика

В каталог добавлены три новых предмета:

| Код | Название | Тип |
|---|---|---|
| `WHEEL_FRAME_EMERALD_VINE` | Изумрудная лоза | Рамка аватара |
| `WHEEL_BACKGROUND_MISTY_RUINS` | Затерянные руины | Фон профиля |
| `TITLE_LUCKY` | Везунчик | Титул |

Оригиналы ресурсов Flutter лежат в `mobile/assets/profile_frames/emerald_vine.png` и `mobile/assets/profile_backgrounds/misty_ruins.png`. Путь к файлу хранится в `items.image_url`.

Первое получение записывается в `user_inventory` с редкостью конкретного дропа. Повторный дроп того же предмета не увеличивает количество, а конвертируется в ОО. Принята простая ограниченная компенсация по редкости: 50/100/150/200% цены вращения. При цене 100 ОО повтор превращается в 50/100/150/200 ОО. Компенсация записывается в общую историю ресурсов.

Полученная косметика появляется в экранах «Рамки аватара», «Фоны профиля» и «Титулы». Выбор сохраняется на сервере в `user_profile_cosmetics`. Нельзя экипировать предмет, которого нет в инвентаре пользователя или который относится к другому типу.

### Маршрут

Красный сектор `route` пока является заглушкой. Сервер записывает выпадение как `route_placeholder`, но не создаёт маршрут и не выдаёт другую награду. Цена вращения списывается, поскольку это один из секторов текущего колеса.

## 2. Серверные гарантии

- Результат выбирается только backend; клиент не отправляет желаемую категорию или редкость.
- Для одного вращения Flutter сохраняет `operationId` и повторно использует его после сетевой ошибки.
- Уникальный индекс `(user_id, operation_id)` не позволяет создать два результата одной операции.
- Перед списанием блокируется строка баланса пользователя. Параллельные вращения одного аккаунта обрабатываются последовательно.
- Списание, выдача награды, преобразование дубликата и запись `wheel_spins` выполняются в одной транзакции PostgreSQL. При ошибке транзакция откатывается целиком.
- Внутренние операции начисления ОО используют отдельные idempotency UUID, чтобы повтор HTTP-запроса не удвоил дебет или награду.
- Контроллеры разрешают доступ только владельцу `userId`; POST/PUT проходят обычную CSRF-проверку приложения.

## 3. API

Все пути ниже требуют активную авторизованную сессию пользователя.

### Получить конфигурацию колеса и баланс

`GET /api/users/{userId}/wheel`

Возвращает `spinCost`, `resourceBalance`, `categories[]` и `rarities[]`. Категории и вероятности читаются из PostgreSQL, чтобы UI отображал ту же конфигурацию, которой пользуется сервер.

### Выполнить вращение

`POST /api/users/{userId}/wheel/spin`

Заголовки: `Content-Type: application/json` и CSRF-заголовок приложения.

Тело:

```json
{
  "operationId": "e6a51a71-846c-42d7-ae15-845a77e4f2e8"
}
```

Ответ включает `spinId`, `operationId`, `spinCost`, `categoryCode`, `categoryName`, `categoryChance`, `rarityCode`, `rarityName`, `rarityChance`, `rewardCode`, `rewardName`, `rewardType`, поля количества/длительности, `duplicateConverted`, `duplicateCompensation`, `routePlaceholder`, `resourceBalance`, `createdAt` и `replayed`.

При повторной отправке того же `operationId` сервер возвращает прежний результат с `replayed=true`, не выполняя ещё одно списание.

### История

`GET /api/users/{userId}/wheel/history?limit=20`

`limit` ограничивается сервером диапазоном 1–50.

### Получить полученную косметику и выбранное оформление

`GET /api/users/{userId}/profile/cosmetics`

Ответ содержит `ownedItems[]` и три выбранных слота: `selectedFrameItemId`, `selectedBackgroundItemId`, `selectedTitleItemId` (а также соответствующие коды).

### Изменить оформление профиля

`PUT /api/users/{userId}/profile/cosmetics`

Тело:

```json
{
  "frameItemId": 123,
  "backgroundItemId": 456,
  "titleItemId": 789
}
```

Каждое поле может быть `null`, чтобы очистить соответствующий слот. Непустые ID должны принадлежать этому пользователю и соответствовать типу слота.

## 4. Установка в существующий проект

### Шаг 1. Сделать резервную копию БД

Из PowerShell или CMD, где доступен `pg_dump`:

```powershell
pg_dump -U postgres -Fc -f "C:\temp\ludostep_before_wheel.dump" ludostep
```

### Шаг 2. Применить миграцию V12

Перейти в корень проекта (папка, в которой находятся `backend`, `mobile` и `database`) и выполнить:

```powershell
psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f ".\database\migrations\V12__wheel_backend.sql"
```

Миграция обёрнута в транзакцию и не удаляет пользовательские записи. Её можно безопасно повторить: каталог и конфигурация обновляются по кодам, а история и пользовательский инвентарь не очищаются.

**Не запускайте `database/ludostep.sql` для обновления существующей БД** — это базовый скрипт создания структуры, а не миграция.

### Шаг 3. Проверить результат миграции

В корне проекта:

```powershell
psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f ".\database\checks\check_wheel_backend.sql"
```

В конце должен появиться результат `WHEEL_BACKEND_SCHEMA_OK`. Если проверка выдаёт исключение, не запускайте приложение с неполной схемой — сохраните вывод ошибки.

### Шаг 4. Запустить backend

В папке `backend` запустить Spring Boot тем же способом, которым уже запускался текущий проект:

```powershell
.\mvnw.cmd spring-boot:run
```

В текущем PowerShell должны быть установлены `JAVA_HOME` на JDK 25, `DB_PASSWORD` и `LUDOSTEP_GAME_ZONE=Europe/Amsterdam` (или часовой пояс, согласованный с сервером шагов/серий).

Ожидаемая строка запуска: `Started BackendApplication` и Tomcat на порту 8080.

### Шаг 5. Собрать Flutter

В другом окне PowerShell:

```powershell
cd ..\mobile
flutter pub get
flutter analyze
flutter run
```

Не удаляйте приложение и не очищайте данные: для этой функции это не требуется.

## 5. Быстрая проверка после установки

1. Войдите под существующим пользователем.
2. Откройте колесо: конфигурация должна загрузиться с backend, цена отображаться как 100 ОО.
3. Выполните вращение и проверьте, что баланс уменьшился ровно на 100 ОО, затем увеличился на сумму приза, если выпала категория `resource` или выдан дубликат.
4. Если выпал модификатор, в инвентаре бонусов должно появиться ровно `+1` к соответствующему варианту.
5. Если выпала рамка, фон или титул — откройте нужную категорию внешнего вида в профиле. Новый предмет должен быть доступен для выбора.
6. После выбора косметики закройте и повторно откройте профиль: выбранный предмет должен сохраниться.
7. Повторный HTTP-запрос с тем же `operationId` должен вернуть тот же `spinId` и `replayed=true`, не списывая ОО снова.

Для ручной проверки последних вращений:

```sql
SELECT id, operation_id, cost_paid, category_code, rarity_code,
       reward_code, reward_type, reward_amount,
       duplicate_converted, duplicate_compensation, created_at
FROM wheel_spins
WHERE user_id = 9
ORDER BY created_at DESC, id DESC
LIMIT 20;

SELECT amount, earn_total, spent_total
FROM resources
WHERE user_id = 9;
```

## 6. Состав изменённых компонентов

### Backend

- `backend/src/main/java/com/ludostep/backend/service/WheelService.java`
- `backend/src/main/java/com/ludostep/backend/controller/WheelController.java`
- `backend/src/main/java/com/ludostep/backend/service/ProfileCosmeticsService.java`
- `backend/src/main/java/com/ludostep/backend/controller/ProfileCosmeticsController.java`
- `backend/src/main/java/com/ludostep/backend/service/ResourceService.java` — используется существующий ledger без отдельной валюты; его бизнес-правила не заменяются wheel-реализацией.
- `database/migrations/V12__wheel_backend.sql`
- `database/checks/check_wheel_backend.sql`

### Flutter

- `mobile/lib/core/network/api_client.dart`
- `mobile/lib/features/home/screens/wheel_screen.dart`
- `mobile/lib/features/home/screens/home_screen.dart`
- `mobile/lib/features/profile/services/appearance_preferences.dart`
- `mobile/lib/features/profile/screens/appearance_panel.dart`
- `mobile/lib/features/profile/widgets/profile_panel.dart`
- `mobile/lib/features/profile/widgets/profile_avatar.dart`
- `mobile/pubspec.yaml`
- `mobile/assets/profile_frames/emerald_vine.png`
- `mobile/assets/profile_backgrounds/misty_ruins.png`

## 7. Что не входит в эту версию

- Генерация/открытие реального маршрута из красного сектора.
- Покупка отдельных вариантов одной рамки/фона: сейчас реализовано по одному новому предмету каждого типа.
- Экран отдельной подробной истории вращений; серверный API истории уже доступен.

## 8. Ограничения проверки в этой среде

Структура проекта, API-связи и миграция проверены по исходникам. В этой среде нет JDK 25, PostgreSQL и Flutter SDK; Maven Wrapper также не смог скачать Maven из сети. Поэтому сборка Maven, запуск миграции на реальной БД и `flutter analyze` здесь не подтверждены. Их нужно выполнить на машине проекта после резервной копии и миграции.
