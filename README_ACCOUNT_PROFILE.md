# Ludo-Step — account editing, password change, and avatar upload

This package contains coordinated Flutter + Spring Boot changes for the profile's "Personal data" screen.

## What is included

### Flutter
- Saves display name, username, and email through `PUT /api/users/{id}/account`.
- Changes password through `PUT /api/users/{id}/password` after entering the current password.
- Selects a profile image from the gallery and uploads JPEG/PNG through `POST /api/users/{id}/avatar`.
- Loads the protected image through `GET /api/users/{id}/avatar` and displays it in profile widgets.
- Keeps the existing session cookie, CSRF flow, sign-in/sign-out, profile drawer animation (550 ms), Health Connect screen, and step-sync methods.
- Image limit: 5 MiB. The client detects JPEG/PNG by file signature, not by filename extension.

### Backend
- Adds `display_name` and `avatar_storage_key` to the `users` entity and response DTO.
- Sets `display_name = username` for new registrations.
- Adds authenticated owner-only account and password endpoints.
- Checks current password using the existing BCrypt `PasswordEncoder` and stores only the new BCrypt hash.
- Checks username/email uniqueness and returns HTTP 409 for collisions.
- Stores avatar files outside PostgreSQL under `${user.home}/.ludostep/avatars` by default; only a server-generated UUID key is stored in the database.
- Validates decoded image content as JPEG/PNG, limits file size to 5 MiB and dimensions to 4096x4096 / 16 megapixels, and serves the image only through the authenticated endpoint.
- Keeps the current session active after profile/password updates.

## Important: apply the database migration first

The existing database already contains users. This is a safe forward-only migration and does not drop or recreate the database.

1. Stop the backend with `Ctrl+C`.
2. From the repository root, optionally make a backup:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\pg_dump.exe" -U postgres -h localhost -p 5432 -d ludostep -F c -f ".\ludostep-before-account-profile.backup"
```

3. Apply the migration exactly once:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" -U postgres -h localhost -p 5432 -d ludostep -W -v ON_ERROR_STOP=1 -f ".\database\migrations\V2__account_profile_fields.sql"
```

4. Verify the columns exist:

```sql
SELECT column_name
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'users'
  AND column_name IN ('display_name', 'avatar_storage_key')
ORDER BY column_name;
```

Expected: `avatar_storage_key` and `display_name`.

**Do not run `database/ludostep.sql` to apply this update.** That script is for a fresh local database and contains database recreation statements. The new migration only alters the existing `users` table and fills `display_name` from each user's username.

For tests that use `ludostep_test`, either apply the same migration to that test database or recreate that dedicated test database from the updated `database/ludostep_test.sql`.

## Install the files

Merge the `backend`, `database`, and `mobile` folders from this archive into the existing repository, preserving directory structure. Replace only the matching files. The archive intentionally does not include the entire project or generated build folders.

## Start and test

Backend (PowerShell, from `backend`):

```powershell
$env:JAVA_HOME = "C:\Program Files\Eclipse Adoptium\jdk-25.0.5.10002-hotspot"
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
$env:DB_PASSWORD = Read-Host "Введите пароль PostgreSQL"
.\mvnw.cmd test
.\mvnw.cmd spring-boot:run
```

Flutter (second terminal, from `mobile`):

```powershell
flutter pub get
flutter run
```

## API contract

All account endpoints require the authenticated session cookie and a current CSRF token. Every endpoint checks that the signed-in user owns `{id}`.

### Update account

`PUT /api/users/{id}/account`

```json
{
  "displayName": "Игрок Ludo-Step",
  "username": "player_17",
  "email": "player@example.com"
}
```

Response: `200 OK` with updated `UserResponse`. Username/email conflicts: `409 Conflict`.

### Change password

`PUT /api/users/{id}/password`

```json
{
  "currentPassword": "old-password",
  "newPassword": "new-password"
}
```

Response: `204 No Content`. New password must be 8–72 characters and no more than 72 UTF-8 bytes. The old password is verified before replacement.

### Upload avatar

`POST /api/users/{id}/avatar`, `multipart/form-data`, one file field named `file`.

Allowed decoded image formats: JPEG and PNG. Max size: 5 MiB. Response:

```json
{ "avatarUrl": "/api/users/17/avatar" }
```

### Read avatar

`GET /api/users/{id}/avatar`

Returns JPEG/PNG bytes with `X-Content-Type-Options: nosniff`. A user can only read their own avatar.

## Notes

- Avatar bytes are not stored in PostgreSQL. They are stored in the local backend user's home directory by default. Back up that directory together with the database if you need to preserve profile pictures.
- `UserResponse` never exposes the password hash.
- The backend snapshot supplied for this work uses manual SQL scripts rather than Flyway/Liquibase, so the migration is included as a manual forward-only SQL file.
- Java 25 is required by the existing `pom.xml`. The current execution environment did not have JDK 25 or Flutter installed, so a local Maven/Flutter build could not be run here. Run the provided test/build commands on the development machine before pushing.
