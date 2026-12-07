# Инвентарь и множители — серверный этап

База: Project-Ludostep-main(5).zip. Перед запуском применить `database/migrations/V6__bonus_inventory.sql` отдельно к `ludostep` и `ludostep_test` после V5. Миграция одноразовая, транзакционная; для `btree_gist` требуются права CREATE в базе и установленное стандартное расширение PostgreSQL. Полные схемы содержат V6, но пересоздают базы — не запускайте их на существующих данных.

Существующие поддерживаемые записи `bonuses` и количества `user_bonuses` сохраняют ID. Если обнаружены старые назначения или неизвестные определения бонусов, либо дублирующиеся коды, миграция завершится ошибкой и откатится: такие данные требуют отдельного решения. Каталог из семи типов заполняется при миграции. Пользователю автоматически бонусы не выдаются. `imageUrl` — путь будущего Flutter-ассета, не URL сервера; бинарные изображения войдут в мобильный патч.

## Правила

- Все игровые записи изменяются в транзакции. Блокировки: `resources` пользователя → дневные шаги → начисления. Все будущие сервисы, одновременно меняющие баланс/шаги/бонусы, должны соблюдать этот порядок.
- `ludostep.game.zone=UTC` — временное определение игрового дня. `serverDate` и `gameZone` возвращаются клиенту. Даты шагов остаются датами, переданными клиентом; окончательное согласование часовых поясов отложено. Не меняйте зону в работающей игре без отдельного плана миграции.
- Назначение только сегодня/завтра, даты включительные. PostgreSQL exclusion constraint запрещает пересечения даже при прямой вставке строк. Списание и начисление атомарны. Заморозка есть в каталоге, но назначать её нельзя.
- Повтор запроса с прежним `operationId`, бонусом и датой возвращает то же назначение и текущий баланс/остаток; изменение параметров под тем же UUID — конфликт. Клиент должен сохранять UUID до выяснения результата, даже при таймауте или смене суток.
- Выдача — внутренний `BonusService.grant(userId, bonusId, count)`, в транзакции игрового сервиса с его собственной защитой от повторной выдачи. Публичного метода выдачи нет.
- Все запросы требуют авторизованной cookie-сессии; POST также требует CSRF. Для пользовательских URL проверяется ID владельца. Старый клиент ещё не интегрирован с этим API: его локальные демобонусы не считаются серверными.

## Контракт JSON

| Метод | URL | Ответ |
| --- | --- | --- |
| GET | `/api/bonuses` | массив Bonus |
| GET | `/api/users/{userId}/bonuses` | `{serverDate, gameZone, bonuses: [{bonus, quantity}], activations: [...]}` |
| GET | `/api/users/{userId}/bonuses/activations` | массив Activation, включая истёкшие |
| POST | `/api/users/{userId}/bonuses/{bonusId}/preview` | `{startDate, endDate, quantity, overlaps, canActivate, reason, serverDate, gameZone}` |
| POST | `/api/users/{userId}/bonuses/{bonusId}/activate` | `{activation, remainingQuantity, resourceSnapshot}` |

Bonus: `id, code, name, description, bonusType, effectHundredths, durationDays, imageUrl, rarity, rarityColor, rarityOrder`.
Activation: `id, bonusId, bonusCode, operationId, startDate, endDate, multiplierHundredths, createdAt`.

Preview body: `{"startDate":"YYYY-MM-DD"}`.
Activate body: `{"startDate":"YYYY-MM-DD","operationId":"UUID"}`.

Ошибки: 400 (неверные дата/JSON/UUID), 401 (нет сессии), 403 (чужой аккаунт/CSRF), 404 (бонус отсутствует), 409 (недостаточно бонусов, пересечение, заморозка, повтор UUID с другими параметрами). Preview для существующего бонуса возвращает 200 с `canActivate=false` и `reason` из `UNSUPPORTED_BONUS`, `INSUFFICIENT_BONUSES`, `OVERLAPPING_PERIOD`. Preview не резервирует бонус и не гарантирует последующее назначение.

`GET /api/users/{userId}/resources/snapshot` сохраняет старые поля и добавляет `multipliers: [{stepDate, multiplierHundredths}]`, в том числе даты без шагов и исторические назначения. `days` по-прежнему включает только фактические дневные записи. Клиент на следующем этапе должен использовать `multipliers` при отсутствии `days[date].multiplierHundredths`, брать текущий курс до появления зафиксированного дневного курса и сохранять всё вместе с версией. Активация увеличивает версию даже при отсутствии шагов.

## Проверка

В Windows PowerShell, из корня:

```powershell
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
& $psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f database/migrations/V6__bonus_inventory.sql
& $psql -U postgres -d ludostep_test -v ON_ERROR_STOP=1 -f database/migrations/V6__bonus_inventory.sql
cd backend
.\mvnw.cmd clean test
```

Для целевых тестов: `.\mvnw.cmd '-Dtest=BonusInventoryIntegrationTest,ResourceConcurrencyIntegrationTest,DailyStepsServiceTest,DailyStepsIntegrationTest' test`.

Тесты работают на `ludostep_test`. Не выдавайте бонусы обычным пользователям в рабочей БД до подключения мобильного интерфейса. Старый Flutter не учитывает новое поле `multipliers` для дней без серверных шагов и содержит демонстрационные механики; это будет исправлено следующим патчем.
