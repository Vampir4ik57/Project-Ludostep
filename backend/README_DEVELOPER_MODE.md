# LudoStep: инструменты разработчика

Основа — срез `Project-Ludostep-main(6).zip` с исправлением `LudoStep-startup-sync-fix.patch`.
Вместе с серверным патчем требуется мобильный патч `LudoStep-developer-mobile.patch`.

## Установка

При остановленном Backend, после уже применённых V6 и V7, из корня проекта:

```powershell
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
& $psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f database/migrations/V8__developer_adjustments.sql
& $psql -U postgres -d ludostep_test -v ON_ERROR_STOP=1 -f database/migrations/V8__developer_adjustments.sql
```

V8 создаёт только журнал тестовых корректировок. Существующие шаги, ресурсы, инвентари и профили не меняются. Полные SQL-скрипты пересоздания БД не запускать. Мобильная SQLCipher автоматически обновляется с v5 до v6 без очистки данных.

```powershell
cd backend
$env:DB_PASSWORD = 'ПАРОЛЬ_POSTGRESQL'
.\mvnw.cmd clean test
$env:LUDOSTEP_DEV_MODE = 'true'
.\mvnw.cmd spring-boot:run
```

Без `LUDOSTEP_DEV_MODE=true` тестовый endpoint не регистрируется. Роли, список разрешённых аккаунтов и дополнительная авторизация не вводятся; в режиме разработки любой обычный авторизованный пользователь может изменять свой баланс и инвентарь. Не включать на общедоступном сервере.

## API

`POST /api/users/{userId}/developer/adjust` — обычная cookie-сессия и CSRF. Для ресурсов `bonusId: null`, для бонусов — ID из `GET /api/users/{userId}/bonuses`. `delta` — целое ненулевое число в диапазоне от -1000000000 до 1000000000. `operationId` — UUID. Ответ `{"ok":true}`. Повтор с тем же UUID и теми же параметрами не изменяет данные повторно. Нельзя списывать больше подтверждённого баланса/наличия. Удалять активные назначения через этот API нельзя.

Ресурс обновляется транзакционно под существующей блокировкой `resources`; корректировки учитываются в `earn_total`/`spent_total`, повышают `resource_version`, получают тип `adjustment` в `resource_transactions` и подписанную величину в `developer_adjustments`. Бонусы меняют только `user_bonuses.quantity`, также под блокировкой баланса. Обычная выдача, начисления, шаговый endpoint и назначение множителей сохраняются.

## Мобильная панель

Панель доступна в debug-сборках; специальную developer APK можно собрать с `--dart-define=LUDOSTEP_DEV_MODE=true`. Открытие: профиль → помощь и поддержка → сообщить об ошибке → `??open&dev&mod??` → кнопка подтверждения. Обычные сообщения об ошибках не меняются.

Шестерёнка на входе/регистрации и ссылка на экране ошибки восстановления сессии открывают те же настройки подключения. Укажите полный HTTP(S)-адрес с портом. Новый адрес проверяется через публичный CSRF endpoint без старой cookie и сохраняется в Secure Storage. При смене адреса требуется повторный вход; локальные шаги/профиль остаются. `LUDOSTEP_API_URL` используется только как первоначальный адрес, пока нет сохранённой настройки.

**Важно:** смена адреса предназначена только для того же экземпляра Backend и той же PostgreSQL. Идентификатор БД и разделение локальных данных по разным серверам намеренно не реализованы. Не переключайте один локальный профиль между независимыми БД.

DEV-шаги: положительная добавка на текущую локальную дату активного аккаунта, сохранённая отдельно от реального счётчика в `local_daily_steps.dev_steps`. `step_count` содержит итог. Health Connect остаётся неизменным. Штатный REST sync отправляет абсолютный итог, сервер начисляет ресурс по обычным правилам. Уменьшение шагов, перенос DEV-добавок между устройствами, отмена начислений и изменение часовых поясов не входят в этот этап.

Общая синхронизация отправляет шаги и обновляет ресурс/инвентарь. Отдельно можно читать Health Connect, проверить Backend, посмотреть состояние сессии и очередь неотправленных дней, скопировать отчёт без паролей, ключей и токенов. Неопределённая серверная корректировка сохраняется локально; кнопка повторения использует тот же UUID. Новые серверные корректировки не выполняются офлайн.

## Тестирование

```powershell
cd mobile
flutter pub get
flutter analyze
flutter test --reporter expanded
flutter test integration_test/developer_storage_test.dart -d 61cdc3ca --reporter expanded
flutter test integration_test/bonus_inventory_api_test.dart -d 61cdc3ca --reporter expanded
flutter test integration_test/offline_session_test.dart -d 61cdc3ca --reporter expanded
flutter test integration_test/step_attribution_storage_test.dart -d 61cdc3ca --reporter expanded
```

Затем обычная сборка с актуальным IP, например:

```powershell
flutter run -d 61cdc3ca --dart-define=LUDOSTEP_API_URL=http://192.168.1.101:8080
```

Проверьте добавление шагов и последующее чтение реальных шагов, начисление ресурса с активным множителем, +/- ресурсов и всех бонусов, сохранение адреса после перезапуска, работу синхронизации после смены адреса и повторного входа. Для фона необходимо реальное устройство и разрешения Health Connect; автоматический запуск фоновой задачи зависит от Android. Проверка REST на loopback использует имитацию серверных ответов, а не работающий Backend.
