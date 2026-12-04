# Files in this patch

## Flutter
- `mobile/lib/core/network/api_client.dart`
- `mobile/lib/features/home/screens/home_screen.dart`
- `mobile/lib/features/profile/screens/personal_data_panel.dart`
- `mobile/lib/features/profile/widgets/profile_panel.dart`
- `mobile/lib/features/profile/widgets/profile_avatar.dart`
- `mobile/pubspec.yaml`
- `mobile/ios/Runner/Info.plist`

## Backend
- `User` entity, `UserRepository`, `UserService`, `UserController`, `UserResponse`
- account and password request DTOs
- `AvatarService` and `AvatarStorageService`
- `GlobalExceptionHandler` and multipart/storage configuration
- test updates and new account/avatar unit tests

## Database
- `V2__account_profile_fields.sql` forward migration
- updated `ludostep.sql` and `ludostep_test.sql` schemas for fresh databases

See `README_ACCOUNT_PROFILE.md` before applying the files. In particular, apply the forward migration to the existing `ludostep` database before restarting the backend. Do not rerun the destructive initial `ludostep.sql` against an existing database.
