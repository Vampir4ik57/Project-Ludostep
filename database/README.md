# LudoStep — схема базы данных PostgreSQL

## Запуск базы данных

Для создания базы данных ludostep и всех необходимых таблиц выполните SQL-скрипт из служебной базы данных postgres с помощью psql:

psql -U postgres -d postgres -f ludostep.sql


### Если команда psql не распознаётся

Укажите полный путь к исполняемому файлу PostgreSQL (для версии 18):

& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -d postgres -f ludostep.sql

После запуска потребуется ввести пароль пользователя postgres.

**Внимание!** Скрипт удаляет существующую базу данных ludostep вместе со всеми хранящимися в ней данными, а затем создаёт её заново. Перед запуском убедитесь, что в базе нет важных данных, которые необходимо сохранить.

В дополнительно создана отдельная база данных для тестирования ludostep_test. Запуск её аналогичен основной, но производится из файла ludostep_test.sql

## Восстановление обязательного username (V14)

`V14__restore_required_unique_username.sql` — безопасная миграция вперёд для существующей БД.
Она возвращает `users.username` как обязательный уникальный логин, снимает `NOT NULL` с `display_name` и заполняет логины существующих аккаунтов, у которых столбец отсутствует или пуст.

Миграция не удаляет пользователей, записи профиля, балансы или историю операций. Для существующих заполненных username сохраняется значение (нормализуется к нижнему регистру); для старых аккаунтов без логина он формируется из display_name или email с уникальным суффиксом при совпадении.

Запускать один раз после V13 (или после всех ранее применённых миграций) на остановленном backend. Не запускать повторно `database/ludostep.sql`: этот базовый скрипт пересоздаёт БД.

## Основные маршруты (V18)

После V17, при остановленном backend, сделайте резервные копии обеих БД и примените
`migrations/V18__main_routes.sql` один раз к каждой БД (`ludostep`, `ludostep_test`),
используя `psql -v ON_ERROR_STOP=1`. Затем выполните `checks/check_main_routes.sql`.
Не запускайте базовые скрипты пересоздания БД для обновления существующей установки.

V18 атомарно заменяет `route_points` на `points`, удаляет пустые `places` и
`unlocked_places`, удаляет тип награды `place` и создаёт `unlocked_points` и
`daily_route_accruals`. При наличии старых мест или связанных наград миграция
останавливается без удаления данных. Существующие маршруты остаются в БД,
но не публикуются автоматически. Новый маршрут имеет 19 точек, 72 изгиба и 2863 км.

V18 только готовит схему и каталог. Начисление прогресса и выбор маршрута будут
выполняться сервером в следующем этапе. Не заполняйте `daily_route_accruals` вручную:
это глобальная граница обработанных шагов пользователя за дату, а не прогресс маршрута.
Первичная инициализация должна под блокировкой пользователя выбрать маршрут по
`is_default`, обработать исторические шаги ровно один раз, открыть достигнутые точки
и сохранить границы обработки в той же транзакции. При смене маршрута сначала
обрабатываются известные шаги; поздние приращения относятся к текущему маршруту.
Излишек после завершения отмечается обработанным, но не переносится. Коэффициент
1200 шагов/км пока сохраняется. Пути `assets/routes/middle_earth.png` и
`assets/routes/hobbiton.png` зарезервированы для будущей клиентской интеграции.

## V19: 65 cm step length
Stop the backend and back up both databases. Apply V19 once after V18 to each existing database. It copies published progress_distance to integer distance_cm, without changing step watermarks, visits, or rewards. Pending steps first processed after the upgrade use 65 cm. Deploy updated backend and mobile together.

The full ludostep.sql and ludostep_test.sql scripts now embed the original schema and all migrations through V19 in order. Run using psql connected to postgres; they DROP and recreate the named database. Never use these scripts to upgrade existing data. Do not reapply migrations after a fresh bootstrap.
