-- Диагностика контракта users после применения V14.
SELECT
    column_name,
    data_type,
    character_maximum_length,
    is_nullable
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'users'
  AND column_name IN ('username', 'display_name')
ORDER BY column_name;

SELECT
    COUNT(*) AS total_users,
    COUNT(*) FILTER (WHERE username IS NULL OR BTRIM(username) = '') AS missing_usernames,
    COUNT(*) FILTER (WHERE display_name IS NULL OR BTRIM(display_name) = '') AS empty_display_names,
    COUNT(DISTINCT LOWER(username)) AS distinct_usernames_case_insensitive
FROM public.users;

SELECT LOWER(username) AS normalized_username, COUNT(*) AS duplicate_count
FROM public.users
GROUP BY LOWER(username)
HAVING COUNT(*) > 1;
