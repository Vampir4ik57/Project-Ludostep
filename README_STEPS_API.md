# Daily steps API (User without username)

Apply after LudoStep-remove-username.zip. This patch includes only the eight DailySteps Java files; no mobile, user/authentication, or schema files are overwritten.

PUT /api/users/{userId}/daily-steps/{date}
Body: {"stepCount":8500}
Response: {"stepDate":"2026-12-04","stepCount":8500}

Authentication: existing email/password login, session cookie and CSRF token. The principal is the numeric users.id, not email or display name. The owner check uses this ID. PostgreSQL uses UNIQUE(user_id, step_date). Repeated uploads store the maximum count, not the sum; downward corrections are not supported by this policy.

Before tests, apply database/migrations/V3__remove_user_login_name.sql from the username-removal patch to the development and test databases (backup first). Do not recreate the development database. The test profile targets ludostep_test.

PowerShell, from backend:

    .\mvnw.cmd '-Dtest=DailyStepsControllerTest,DailyStepsServiceTest' test
    $env:DB_PASSWORD="your database password"
    .\mvnw.cmd '-Dtest=DailyStepsIntegrationTest' test

16 tests: 7 controller, 5 service, 4 integration. Two integration tests use actual registration and email login, with same display name across accounts. CSRF is supplied by Spring Security test helpers. Tests not executed here: JDK 25 unavailable. No server synchronization client changes.
