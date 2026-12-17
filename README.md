# LudoStep

LudoStep превращает ежедневные шаги в путешествие по интерактивной карте. Игрок проходит маршрут от Хоббитона до Роковой горы, открывает локации и читает их истории. За активность и задания он получает ресурсы, достижения и бонусы.

В репозитории есть проекты **Android и iOS**. Ниже описан локальный запуск на Android из PowerShell. Шаги приложение получает из Android Health Connect. В этой версии источник шагов для iOS не реализован.

## Как устроен проект

| Компонент | Технологии и назначение |
| --- | --- |
| [mobile](mobile/) | Flutter и Dart. Карта, дневник путешествия, задания, инвентарь, серии активности, колесо наград и профиль. SQLCipher хранит локальные данные, Workmanager запускает фоновые задачи. |
| [backend](backend/) | Java 25, Spring Boot 4.2.0, Spring Security, Spring Data JPA и Spring Session JDBC. REST API управляет аккаунтами, сессиями, игровым прогрессом и наградами. |
| [database](database/) | PostgreSQL 18. Скрипты создают основную и тестовую базы. В [checks](database/checks/) находятся SQL-проверки. |
| [docker-compose.yml](docker-compose.yml) | Запускает PostgreSQL и собирает сервер через Maven Wrapper. Клиент запускается отдельно на устройстве. |

## 1. Подготовить окружение

Установите Docker Desktop с Docker Compose, Flutter SDK и Android Studio с Android SDK Platform 37, Platform-Tools и эмулятором. Для зафиксированных зависимостей нужны Flutter от 3.47.0 и Dart 3.14.x или новее в пределах 3.x. Минимальный уровень Android в проекте — API 26. Для проверки шагов понадобится устройство с работающим Health Connect.

Запустите Docker Desktop. Откройте PowerShell в каталоге с `docker-compose.yml` и проверьте инструменты.

```powershell
docker version
docker compose version
flutter doctor -v
```

Для запуска через Docker отдельно устанавливать PostgreSQL, Maven и серверный JDK 25 не требуется. Для сборки Android проверьте раздел Android toolchain в выводе Flutter.

## 2. Запустить сервер и базу данных

При первом запуске создайте файл настроек в корне проекта.

```powershell
if (!(Test-Path .env)) { Copy-Item .env.example .env }
notepad .env
```

Задайте непустой пароль в строке `POSTGRES_PASSWORD=`, сохраните файл и закройте редактор. Для эмулятора и USB оставьте остальные настройки по умолчанию. Файл `.env` исключён из Git.

```powershell
docker compose config --quiet
docker compose up -d --build
docker compose ps
```

При первом запуске Docker загружает образы, собирает сервер и создаёт базы. Дождитесь статуса `healthy` у `db` и `backend`. Проверьте API с компьютера.

```powershell
Invoke-RestMethod http://127.0.0.1:8080/api/users/csrf
```

В ответе должны быть поля `token` и `headerName`. Если сервис ещё запускается, посмотрите журнал командой `docker compose logs --tail 100 db backend`.

| Параметр в .env | По умолчанию | Назначение |
| --- | --- | --- |
| `BACKEND_PORT` | `8080` | Порт API на компьютере |
| `DB_PORT` | `5433` | Порт PostgreSQL на компьютере. Внутри Docker сервер обращается к `db:5432` |
| `BACKEND_BIND_ADDRESS`, `DB_BIND_ADDRESS` | `127.0.0.1` | Доступ с локального компьютера |
| `LUDOSTEP_GAME_ZONE` | `Europe/Moscow` | Часовой пояс игровых суток |
| `LUDOSTEP_DEV_MODE` | `false` | Серверные функции разработчика отключены |

## 3. Запустить Android-приложение

Запустите эмулятор в Device Manager или подключите телефон с включённой отладкой по USB. На телефоне подтвердите разрешение на отладку. Из корня проекта выполните команды ниже.

```powershell
cd mobile
flutter pub get
flutter devices
```

Выберите один из вариантов. Вместо примера ID подставьте идентификатор Android-устройства из `flutter devices`.

### Эмулятор Android Studio

```powershell
flutter run --debug -d emulator-5554
```

Клиент по умолчанию обращается к `http://10.0.2.2:8080`. Этот адрес ведёт на компьютер из стандартного эмулятора Android.

### Телефон по USB

Перенаправьте порт телефона на компьютер. Укажите свой ID в первой строке. Если Android SDK установлен в другом месте, измените путь к `adb.exe`.

```powershell
$device = 'ID_ТЕЛЕФОНА'
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb -s $device reverse tcp:8080 tcp:8080
flutter run --debug -d $device --dart-define=LUDOSTEP_API_URL=http://127.0.0.1:8080
```

После переподключения телефона может потребоваться снова выполнить `adb reverse`. При изменении `BACKEND_PORT` обновите второй порт в команде `reverse`. Для эмулятора передайте новый адрес через `--dart-define=LUDOSTEP_API_URL=http://10.0.2.2:НОВЫЙ_ПОРТ`.

### Первый вход и проверка шагов

1. На экране входа откройте шестерёнку **Настройки подключения**. Нажмите **Проверить**. Если адрес неверный, введите адрес из выбранного варианта без пути `/api` и нажмите **Сохранить**. Сохранённый адрес имеет приоритет над параметром запуска.
2. Зарегистрируйтесь или войдите в существующий аккаунт. Убедитесь, что открываются главный экран и карта маршрута.
3. Разрешите приложению читать шаги в Health Connect. Если шагов нет, проверьте, что источник активности записывает их в Health Connect и у LudoStep есть доступ к чтению. Для фонового чтения потребуется отдельное разрешение.

Локальный HTTP доступен в отладочной сборке. Для выпуска приложения понадобятся HTTPS и собственная конфигурация подписи Android.

## Проверки и остановка

Из каталога `mobile` можно запустить тесты и собрать отладочный APK.

```powershell
flutter test
flutter build apk --debug
```

Для телефона с процессором ARM64 можно собрать APK только для этой архитектуры командой `flutter build apk --debug --target-platform android-arm64`. Такой APK не подходит для эмулятора x86-64.

Файл сборки появится в `mobile/build/app/outputs/flutter-apk/app-debug.apk` относительно корня проекта. Для завершения `flutter run` нажмите `q` в его терминале.

Для управления контейнерами вернитесь в корень проекта.

```powershell
cd ..
docker compose down
```

Для повторного запуска используйте `docker compose up -d`. После изменения серверного кода пересоберите образ командой `docker compose up -d --build`.

**Сохранность данных.** Обычная остановка сохраняет базы в томе `postgres_data` и аватары в `avatar_data`. Команда `docker compose down -v` удаляет оба тома. При первом запуске с пустым томом Docker выполняет [ludostep.sql](database/ludostep.sql) и [ludostep_test.sql](database/ludostep_test.sql). Оба скрипта включают изменения до V20 и пересоздают соответствующую базу. Не запускайте их поверх нужных данных. Изменение пароля в `.env` не меняет пароль в уже созданной базе.
