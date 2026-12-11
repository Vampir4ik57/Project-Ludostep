package com.ludostep.backend.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.nio.charset.StandardCharsets;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import java.security.SecureRandom;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/**
 * Server-authoritative implementation of the Ludo-Step adventure wheel.
 *
 * Category odds are 25/16/10/14/15/10/5/5. For rewards with rarity variants,
 * rarity is an independent roll with odds 40/30/20/10. It controls the OO payout
 * tier, modifier duration, and rarity recorded for cosmetic ownership. The
 * existing streak-freeze item has one fixed catalog rarity and no variants.
 *
 * A user's resource row is locked before checking idempotency or changing any
 * inventory. The debit, reward, inventory change and wheel history row run in
 * the same transaction.
 */
@Service
public class WheelService {
    private static final String WHEEL_CODE = "ADVENTURE";
    private static final SecureRandom RANDOM = new SecureRandom();

    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final BonusService bonuses;

    public WheelService(JdbcTemplate jdbc, ResourceService resources, BonusService bonuses) {
        this.jdbc = jdbc;
        this.resources = resources;
        this.bonuses = bonuses;
    }

    @Transactional(readOnly = true)
    public WheelInfo info(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_USER_ID");
        }
        WheelConfig config = requireWheel();
        List<Category> categories = categories();
        List<Rarity> rarities = rarities();
        validateDistribution(categories.stream().mapToInt(Category::weight).sum(), "CATEGORY");
        validateDistribution(rarities.stream().mapToInt(Rarity::weight).sum(), "RARITY");

        return new WheelInfo(
                config.spinCost(),
                resources.balance(userId).balance(),
                categories.stream().map(Category::toInfo).toList(),
                rarities.stream().map(Rarity::toInfo).toList());
    }

    @Transactional(readOnly = true)
    public SpinResult completedSpin(long userId, UUID operationId) {
        SpinRow previous = findSpin(userId, operationId);
        if (previous == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "WHEEL_SPIN_NOT_FOUND");
        }
        return toResult(previous, resources.balance(userId).balance(), true);
    }

    /**
     * Spins the wheel once. Repeating the same (userId, operationId) returns
     * the persisted result and never charges the user a second time.
     */
    @Transactional
    public SpinResult spin(long userId, UUID operationId) {
        if (userId <= 0 || operationId == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "OPERATION_ID_REQUIRED");
        }

        // Lock order matches ResourceService, BonusService, task claims and step sync.
        resources.lockBalance(userId);

        SpinRow previous = findSpin(userId, operationId);
        if (previous != null) {
            return toResult(previous, resources.balance(userId).balance(), true);
        }

        WheelConfig config = requireWheel();
        List<Category> categories = categories();
        List<Rarity> rarities = rarities();
        validateDistribution(categories.stream().mapToInt(Category::weight).sum(), "CATEGORY");
        validateDistribution(rarities.stream().mapToInt(Rarity::weight).sum(), "RARITY");

        Category category = chooseWeighted(categories, Category::weight);
        // A streak freeze is a fixed one-day inventory item in the existing
        // economy. It has no rarity variants, so keep its catalog rarity (RARE)
        // instead of showing an Epic/Legendary result that the inventory cannot represent.
        Rarity rarity = "streak_freeze".equals(category.code())
                ? rarityByCode(rarities, "RARE")
                : chooseWeighted(rarities, Rarity::weight);

        // Namespaced server operation IDs are separate from the public spin UUID.
        resources.spend(userId, config.spinCost(), operationKey(userId, operationId, "debit"));
        Award award = grantAward(userId, config.spinCost(), operationId, category, rarity);

        jdbc.update("""
                INSERT INTO wheel_spins(
                    user_id, wheel_id, operation_id, cost_paid, spin_status,
                    category_code, category_name, category_weight,
                    rarity_code, rarity_name, rarity_weight,
                    reward_code, reward_name, reward_type, reward_amount,
                    modifier_hundredths, duration_days, bonus_id, item_id,
                    duplicate_converted, duplicate_compensation
                )
                VALUES (?, ?, ?, ?, 'completed', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                userId,
                config.id(),
                operationId,
                config.spinCost(),
                category.code(), category.name(), category.weight(),
                rarity.code(), rarity.name(), rarity.weight(),
                award.code(), award.name(), award.type(), award.amount(),
                award.modifierHundredths(), award.durationDays(), award.bonusId(), award.itemId(),
                award.duplicateConverted(), award.duplicateCompensation());

        SpinRow saved = findSpin(userId, operationId);
        if (saved == null) {
            throw new IllegalStateException("Wheel spin was not persisted");
        }
        return toResult(saved, resources.balance(userId).balance(), false);
    }

    @Transactional(readOnly = true)
    public List<SpinResult> history(long userId, int requestedLimit) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_USER_ID");
        }
        int limit = Math.max(1, Math.min(requestedLimit, 50));
        long balance = resources.balance(userId).balance();
        List<SpinRow> rows = jdbc.query("""
                SELECT id, operation_id, cost_paid,
                       category_code, category_name, category_weight,
                       rarity_code, rarity_name, rarity_weight,
                       reward_code, reward_name, reward_type, reward_amount,
                       modifier_hundredths, duration_days, bonus_id, item_id,
                       duplicate_converted, duplicate_compensation, created_at
                FROM wheel_spins
                WHERE user_id = ? AND operation_id IS NOT NULL
                ORDER BY created_at DESC, id DESC
                LIMIT ?
                """, (rs, row) -> mapSpin(rs), userId, limit);
        return rows.stream().map(spin -> toResult(spin, balance, false)).toList();
    }

    private Award grantAward(long userId, long spinCost, UUID operationId,
                             Category category, Rarity rarity) {
        return switch (category.code()) {
            case "resource" -> grantResourcePrize(userId, spinCost, operationId, rarity);
            case "multiplier_15", "multiplier_20" -> grantMultiplier(userId, category, rarity);
            case "streak_freeze" -> grantFreeze(userId);
            case "profile_frame" -> grantCosmetic(userId, spinCost, category, rarity,
                    "WHEEL_FRAME_EMERALD_VINE", operationId);
            case "profile_background" -> grantCosmetic(userId, spinCost, category, rarity,
                    "WHEEL_BACKGROUND_MISTY_RUINS", operationId);
            case "title" -> grantCosmetic(userId, spinCost, category, rarity,
                    "TITLE_LUCKY", operationId);
            case "route" -> {
                resources.grantWheelReward(userId, spinCost,
                        operationKey(userId, operationId, "route-refund"));
                yield new Award("ROUTE_REFUND", "Стоимость вращения возвращена",
                        "route_placeholder", spinCost, null, null, null, null, false, null);
            }
            default -> throw new ResponseStatusException(
                    HttpStatus.SERVICE_UNAVAILABLE, "UNKNOWN_WHEEL_CATEGORY");
        };
    }

    private Award grantResourcePrize(long userId, long spinCost, UUID operationId, Rarity rarity) {
        int percent = switch (rarity.code()) {
            case "COMMON" -> 50;
            case "RARE" -> 100;
            case "EPIC" -> 150;
            case "LEGENDARY" -> 200;
            default -> throw new ResponseStatusException(
                    HttpStatus.SERVICE_UNAVAILABLE, "UNKNOWN_WHEEL_RARITY");
        };
        long amount = BigDecimal.valueOf(spinCost)
                .multiply(BigDecimal.valueOf(percent))
                .divide(BigDecimal.valueOf(100), 0, RoundingMode.HALF_UP)
                .longValueExact();
        resources.grantWheelReward(userId, amount,
                operationKey(userId, operationId, "resource-prize"));
        return new Award("OO_" + percent, amount + " ОО (" + percent + "%)", "resource",
                amount, null, null, null, null, false, null);
    }

    private Award grantMultiplier(long userId, Category category, Rarity rarity) {
        String code = multiplierBonusCode(category.code(), rarity.code());
        BonusPrize bonus = requireBonus(code);
        bonuses.grant(userId, bonus.id(), 1);
        String durationText = bonus.durationDays() == 1
                ? "1 день" : bonus.durationDays() + " дня";
        String displayName = bonus.name() + " · " + durationText;
        return new Award(bonus.code(), displayName, "bonus", 1L,
                bonus.effectValue().movePointRight(2).intValueExact(),
                bonus.durationDays(), bonus.id(), null, false, null);
    }

    private Award grantFreeze(long userId) {
        BonusPrize bonus = requireBonus("STREAK_FREEZE");
        bonuses.grant(userId, bonus.id(), 1);
        return new Award(bonus.code(), bonus.name(), "bonus", 1L,
                null, bonus.durationDays(), bonus.id(), null, false, null);
    }

    private Award grantCosmetic(long userId, long spinCost, Category category,
                                Rarity rarity, String itemCode, UUID operationId) {
        ItemPrize item = requireItem(itemCode);
        int inserted = jdbc.update("""
                INSERT INTO user_inventory(user_id, item_id, quantity, obtained_rarity_id)
                VALUES (?, ?, 1, ?)
                ON CONFLICT (user_id, item_id) DO NOTHING
                """, userId, item.id(), rarity.rarityId());

        if (inserted == 1) {
            return new Award(item.code(), item.name(), "cosmetic", 1L,
                    null, null, null, item.id(), false, null);
        }

        // Duplicate cosmetics convert to OO using the rarity-based, capped
        // compensation tiers configured below.
        long compensation = duplicateCompensation(spinCost, rarity.code());
        resources.grantWheelReward(userId, compensation,
                operationKey(userId, operationId, "duplicate-compensation"));
        return new Award(item.code(), item.name() + " · дубликат", "cosmetic",
                compensation, null, null, null, item.id(), true, compensation);
    }

    private long duplicateCompensation(long spinCost, String rarityCode) {
        // Clear, capped compensation: the same 50/100/150/200% tiers used by
        // the wheel's resource prize. This rewards rarer duplicates more
        // generously without turning one duplicate into thousands of OO.
        int percent = switch (rarityCode) {
            case "COMMON" -> 50;
            case "RARE" -> 100;
            case "EPIC" -> 150;
            case "LEGENDARY" -> 200;
            default -> throw new ResponseStatusException(
                    HttpStatus.SERVICE_UNAVAILABLE, "UNKNOWN_WHEEL_RARITY");
        };
        return BigDecimal.valueOf(spinCost)
                .multiply(BigDecimal.valueOf(percent))
                .divide(BigDecimal.valueOf(100), 0, RoundingMode.HALF_UP)
                .longValueExact();
    }

    private String multiplierBonusCode(String categoryCode, String rarityCode) {
        if ("multiplier_15".equals(categoryCode)) {
            return switch (rarityCode) {
                case "COMMON" -> "MULTIPLIER_15_1D";
                case "RARE" -> "MULTIPLIER_15_2D";
                case "EPIC" -> "MULTIPLIER_15_3D";
                case "LEGENDARY" -> "MULTIPLIER_15_3D_LEGENDARY";
                default -> throw new ResponseStatusException(
                        HttpStatus.SERVICE_UNAVAILABLE, "UNKNOWN_WHEEL_RARITY");
            };
        }
        return switch (rarityCode) {
            case "COMMON" -> "MULTIPLIER_20_1D_COMMON";
            case "RARE" -> "MULTIPLIER_20_1D";
            case "EPIC" -> "MULTIPLIER_20_2D";
            case "LEGENDARY" -> "MULTIPLIER_20_3D";
            default -> throw new ResponseStatusException(
                    HttpStatus.SERVICE_UNAVAILABLE, "UNKNOWN_WHEEL_RARITY");
        };
    }

    private BonusPrize requireBonus(String code) {
        List<BonusPrize> matches = jdbc.query("""
                SELECT id, code, name, effect_value, duration_days
                FROM bonuses
                WHERE code = ? AND is_active = TRUE
                """, (rs, row) -> new BonusPrize(
                rs.getLong("id"), rs.getString("code"), rs.getString("name"),
                rs.getBigDecimal("effect_value"), rs.getInt("duration_days")), code);
        if (matches.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "WHEEL_BONUS_CATALOG_MISSING: " + code);
        }
        return matches.getFirst();
    }

    private ItemPrize requireItem(String code) {
        List<ItemPrize> matches = jdbc.query("""
                SELECT id, code, name
                FROM items
                WHERE code = ? AND is_active = TRUE
                """, (rs, row) -> new ItemPrize(
                rs.getLong("id"), rs.getString("code"), rs.getString("name")), code);
        if (matches.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "WHEEL_ITEM_CATALOG_MISSING: " + code);
        }
        return matches.getFirst();
    }

    private WheelConfig requireWheel() {
        List<WheelConfig> matches = jdbc.query("""
                SELECT id, spin_cost
                FROM wheels
                WHERE code = ? AND is_active = TRUE
                """, (rs, row) -> new WheelConfig(rs.getLong("id"), rs.getLong("spin_cost")), WHEEL_CODE);
        if (matches.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "WHEEL_NOT_CONFIGURED");
        }
        WheelConfig config = matches.getFirst();
        if (config.spinCost() <= 0) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "INVALID_WHEEL_COST");
        }
        return config;
    }

    private List<Category> categories() {
        return jdbc.query("""
                SELECT code, display_name, weight
                FROM wheel_prize_categories
                WHERE is_active = TRUE AND weight > 0
                ORDER BY sort_order
                """, (rs, row) -> new Category(
                rs.getString("code"), rs.getString("display_name"), rs.getInt("weight")));
    }

    private List<Rarity> rarities() {
        return jdbc.query("""
                SELECT w.code, w.display_name, w.weight, w.rarity_id,
                       r.color_code, r.sort_order AS rarity_order
                FROM wheel_rarity_weights w
                JOIN rarities r ON r.id = w.rarity_id
                WHERE w.weight > 0
                ORDER BY w.sort_order
                """, (rs, row) -> new Rarity(
                rs.getString("code"), rs.getString("display_name"), rs.getInt("weight"),
                rs.getLong("rarity_id"), rs.getString("color_code"), rs.getInt("rarity_order")));
    }

    private Rarity rarityByCode(List<Rarity> rarities, String code) {
        return rarities.stream()
                .filter(rarity -> code.equals(rarity.code()))
                .findFirst()
                .orElseThrow(() -> new ResponseStatusException(
                        HttpStatus.SERVICE_UNAVAILABLE, "WHEEL_RARITY_CATALOG_MISSING: " + code));
    }

    private <T> T chooseWeighted(List<T> values, java.util.function.ToIntFunction<T> weightOf) {
        int total = values.stream().mapToInt(weightOf).sum();
        if (total <= 0) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "INVALID_WHEEL_ODDS");
        }
        int roll = RANDOM.nextInt(total);
        for (T value : values) {
            roll -= weightOf.applyAsInt(value);
            if (roll < 0) return value;
        }
        return values.getLast();
    }

    private void validateDistribution(int total, String kind) {
        if (total != 100) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "WHEEL_" + kind + "_WEIGHTS_MUST_SUM_TO_100");
        }
    }

    private SpinRow findSpin(long userId, UUID operationId) {
        List<SpinRow> rows = jdbc.query("""
                SELECT id, operation_id, cost_paid,
                       category_code, category_name, category_weight,
                       rarity_code, rarity_name, rarity_weight,
                       reward_code, reward_name, reward_type, reward_amount,
                       modifier_hundredths, duration_days, bonus_id, item_id,
                       duplicate_converted, duplicate_compensation, created_at
                FROM wheel_spins
                WHERE user_id = ? AND operation_id = ?
                """, (rs, row) -> mapSpin(rs), userId, operationId);
        return rows.isEmpty() ? null : rows.getFirst();
    }

    private static SpinRow mapSpin(java.sql.ResultSet rs) throws java.sql.SQLException {
        return new SpinRow(
                rs.getLong("id"),
                rs.getObject("operation_id", UUID.class),
                rs.getLong("cost_paid"),
                rs.getString("category_code"), rs.getString("category_name"), rs.getInt("category_weight"),
                rs.getString("rarity_code"), rs.getString("rarity_name"), rs.getInt("rarity_weight"),
                rs.getString("reward_code"), rs.getString("reward_name"), rs.getString("reward_type"),
                rs.getObject("reward_amount", Long.class),
                rs.getObject("modifier_hundredths", Integer.class),
                rs.getObject("duration_days", Integer.class),
                rs.getObject("bonus_id", Long.class),
                rs.getObject("item_id", Long.class),
                rs.getBoolean("duplicate_converted"),
                rs.getObject("duplicate_compensation", Long.class),
                rs.getObject("created_at", OffsetDateTime.class));
    }

    private SpinResult toResult(SpinRow spin, long balance, boolean replayed) {
        return new SpinResult(
                spin.id(), spin.operationId(), spin.costPaid(),
                spin.categoryCode(), spin.categoryName(), spin.categoryWeight(),
                spin.rarityCode(), spin.rarityName(), spin.rarityWeight(),
                spin.rewardCode(), spin.rewardName(), spin.rewardType(), spin.rewardAmount(),
                spin.modifierHundredths(), spin.durationDays(), spin.bonusId(), spin.itemId(),
                spin.duplicateConverted(), spin.duplicateCompensation(),
                "route_placeholder".equals(spin.rewardType()), balance, spin.createdAt(), replayed);
    }

    private UUID operationKey(long userId, UUID operationId, String purpose) {
        String value = "ludostep:wheel:" + userId + ":" + operationId + ":" + purpose;
        return UUID.nameUUIDFromBytes(value.getBytes(StandardCharsets.UTF_8));
    }

    private record WheelConfig(long id, long spinCost) {}
    private record Category(String code, String name, int weight) {
        CategoryInfo toInfo() { return new CategoryInfo(code, name, weight); }
    }
    private record Rarity(String code, String name, int weight, long rarityId,
                          String colorCode, int sortOrder) {
        RarityInfo toInfo() { return new RarityInfo(code, name, weight, colorCode, sortOrder); }
    }
    private record BonusPrize(long id, String code, String name, BigDecimal effectValue, int durationDays) {}
    private record ItemPrize(long id, String code, String name) {}
    private record Award(String code, String name, String type, Long amount,
                         Integer modifierHundredths, Integer durationDays,
                         Long bonusId, Long itemId, boolean duplicateConverted,
                         Long duplicateCompensation) {}
    private record SpinRow(long id, UUID operationId, long costPaid,
                           String categoryCode, String categoryName, int categoryWeight,
                           String rarityCode, String rarityName, int rarityWeight,
                           String rewardCode, String rewardName, String rewardType, Long rewardAmount,
                           Integer modifierHundredths, Integer durationDays,
                           Long bonusId, Long itemId,
                           boolean duplicateConverted, Long duplicateCompensation,
                           OffsetDateTime createdAt) {}

    public record CategoryInfo(String code, String name, int chance) {}
    public record RarityInfo(String code, String name, int chance, String color, int sortOrder) {}
    public record WheelInfo(long spinCost, long resourceBalance,
                            List<CategoryInfo> categories, List<RarityInfo> rarities) {}
    public record SpinResult(long spinId, UUID operationId, long spinCost,
                             String categoryCode, String categoryName, int categoryChance,
                             String rarityCode, String rarityName, int rarityChance,
                             String rewardCode, String rewardName, String rewardType,
                             Long rewardAmount, Integer modifierHundredths, Integer durationDays,
                             Long bonusId, Long itemId,
                             boolean duplicateConverted, Long duplicateCompensation,
                             boolean routePlaceholder, long resourceBalance,
                             OffsetDateTime createdAt, boolean replayed) {}
}
