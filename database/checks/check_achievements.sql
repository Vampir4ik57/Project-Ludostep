\encoding UTF8
-- Expected: 15 achievements, 9400 OO, 3 gold main-route achievements.
SELECT COUNT(*) AS achievement_count, SUM(r.resource_amount) AS total_reward,
       COUNT(*) FILTER (WHERE a.achievement_type='MAIN_QUESTS' AND a.tier='GOLD'
                        AND r.resource_amount=1000) AS gold_main_routes
FROM achievements a JOIN reward_catalog r ON r.id=a.reward_id
WHERE a.code IS NOT NULL AND a.is_active AND r.reward_type='resource';
SELECT a.code, a.achievement_type, a.tier, a.target_value, r.resource_amount
FROM achievements a JOIN reward_catalog r ON r.id=a.reward_id
WHERE a.code IS NOT NULL AND a.is_active
ORDER BY a.achievement_type, a.target_value;
