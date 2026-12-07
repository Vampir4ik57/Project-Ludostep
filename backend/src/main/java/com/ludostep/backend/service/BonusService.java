package com.ludostep.backend.service;

import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class BonusService {
    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final ZoneId gameZone;

    public BonusService(JdbcTemplate jdbc, ResourceService resources,
                        @Value("${ludostep.game.zone:UTC}") String zone) {
        this.jdbc = jdbc;
        this.resources = resources;
        this.gameZone = ZoneId.of(zone);
    }

    public LocalDate today() { return LocalDate.now(gameZone); }

    private static final String CATALOG_FIELDS = """
            b.id, b.code, b.name, b.description, b.bonus_type, b.effect_value,
            b.duration_days, b.image_url, r.name AS rarity, r.color_code AS rarity_color,
            r.sort_order AS rarity_order
            """;
    private static final String CATALOG_ORDER = " ORDER BY CASE WHEN b.bonus_type='freezing' THEN 1 ELSE 0 END, b.effect_value, b.duration_days, b.id";

    private static Bonus mapBonus(java.sql.ResultSet rs) throws java.sql.SQLException {
        return new Bonus(rs.getLong("id"), rs.getString("code"), rs.getString("name"),
                rs.getString("description"), rs.getString("bonus_type"),
                rs.getBigDecimal("effect_value").movePointRight(2).intValueExact(),
                rs.getInt("duration_days"), rs.getString("image_url"), rs.getString("rarity"),
                rs.getString("rarity_color"), rs.getInt("rarity_order"));
    }

    @Transactional(readOnly = true)
    public List<Bonus> catalog() {
        return jdbc.query("SELECT " + CATALOG_FIELDS + " FROM bonuses b JOIN rarities r ON r.id=b.rarity_id"
                + " WHERE b.is_active" + CATALOG_ORDER, (rs, row) -> mapBonus(rs));
    }

    @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
    public Inventory inventory(long userId) {
        LocalDate date = today();
        var bonuses = jdbc.query("SELECT " + CATALOG_FIELDS + ", COALESCE(ub.quantity,0) AS quantity"
                + " FROM bonuses b JOIN rarities r ON r.id=b.rarity_id"
                + " LEFT JOIN user_bonuses ub ON ub.bonuses_id=b.id AND ub.user_id=?"
                + " WHERE b.is_active" + CATALOG_ORDER,
                (rs, row) -> new OwnedBonus(mapBonus(rs), rs.getInt("quantity")), userId);
        return new Inventory(date, gameZone.getId(), bonuses, activations(userId));
    }

    private static final String ACTIVATION_FIELDS = """
            a.id, a.bonus_id, a.operation_id, a.start_date, a.end_date, a.multiplier,
            b.code, a.created_at
            """;

    private static Activation mapActivation(java.sql.ResultSet rs) throws java.sql.SQLException {
        return new Activation(rs.getLong("id"), rs.getLong("bonus_id"), rs.getString("code"),
                rs.getObject("operation_id", UUID.class), rs.getObject("start_date", LocalDate.class),
                rs.getObject("end_date", LocalDate.class), rs.getBigDecimal("multiplier").movePointRight(2).intValueExact(),
                rs.getObject("created_at", java.time.OffsetDateTime.class));
    }

    @Transactional(readOnly = true)
    public List<Activation> activations(long userId) {
        return jdbc.query("SELECT " + ACTIVATION_FIELDS + " FROM bonus_activations a JOIN bonuses b ON b.id=a.bonus_id"
                + " WHERE a.user_id=? ORDER BY a.start_date, a.id", (rs, row) -> mapActivation(rs), userId);
    }

    private Bonus requireBonus(long bonusId) {
        var rows = jdbc.query("SELECT " + CATALOG_FIELDS + " FROM bonuses b JOIN rarities r ON r.id=b.rarity_id"
                + " WHERE b.id=? AND b.is_active", (rs, row) -> mapBonus(rs), bonusId);
        if (rows.isEmpty()) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Bonus not found");
        return rows.getFirst();
    }

    private int quantity(long userId, long bonusId) {
        return jdbc.queryForObject("""
                SELECT COALESCE((SELECT quantity FROM user_bonuses WHERE user_id=? AND bonuses_id=?),0)
                """, Integer.class, userId, bonusId);
    }

    // Preview is advisory only. Activation rechecks everything under the economy lock.
    @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
    public Preview preview(long userId, long bonusId, LocalDate start) {
        return previewAt(userId, requireBonus(bonusId), start, today());
    }

    private Preview previewAt(long userId, Bonus bonus, LocalDate start, LocalDate today) {
        if (start == null || (!start.equals(today) && !start.equals(today.plusDays(1)))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Start date must be today or tomorrow");
        }
        LocalDate end = start.plusDays(bonus.durationDays() - 1L);
        int quantity = quantity(userId, bonus.id());
        boolean overlap = Boolean.TRUE.equals(jdbc.queryForObject("""
                SELECT EXISTS(SELECT 1 FROM bonus_activations WHERE user_id=?
                    AND start_date<=? AND end_date>=?)
                """, Boolean.class, userId, end, start));
        String reason = !"resource".equals(bonus.bonusType()) ? "UNSUPPORTED_BONUS"
                : quantity == 0 ? "INSUFFICIENT_BONUSES" : overlap ? "OVERLAPPING_PERIOD" : null;
        return new Preview(start, end, quantity, overlap, reason == null, reason, today, gameZone.getId());
    }

    /** Internal rewards API. Only a trusted game service can call this. Reward idempotency
     * belongs to that service; grant must be part of the same transaction as the claim. */
    @Transactional
    public void grant(long userId, long bonusId, int count) {
        if (userId <= 0 || count <= 0) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid bonus grant");
        resources.lockBalance(userId);
        requireBonus(bonusId);
        jdbc.update("""
                INSERT INTO user_bonuses(user_id, bonuses_id, quantity) VALUES (?,?,?)
                ON CONFLICT (user_id, bonuses_id) DO UPDATE SET quantity=user_bonuses.quantity+EXCLUDED.quantity
                """, userId, bonusId, count);
    }

    @Transactional
    public ActivationResult activate(long userId, long bonusId, LocalDate start, UUID operationId) {
        if (operationId == null || start == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Operation ID and start date required");
        }
        resources.lockBalance(userId);
        // Retry before date/quantity validation: a response can be lost across midnight.
        var previous = jdbc.query("SELECT " + ACTIVATION_FIELDS + " FROM bonus_activations a JOIN bonuses b ON b.id=a.bonus_id"
                + " WHERE a.user_id=? AND a.operation_id=?", (rs, row) -> mapActivation(rs), userId, operationId);
        if (!previous.isEmpty()) {
            var existing = previous.getFirst();
            if (existing.bonusId() != bonusId || !existing.startDate().equals(start)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Operation ID already used");
            }
            return new ActivationResult(existing, quantity(userId, bonusId), resources.snapshot(userId));
        }
        Bonus bonus = requireBonus(bonusId);
        Preview preview = previewAt(userId, bonus, start, today());
        if (!preview.canActivate()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, preview.reason());
        }
        int changed = jdbc.update("""
                UPDATE user_bonuses SET quantity=quantity-1 WHERE user_id=? AND bonuses_id=? AND quantity>0
                """, userId, bonusId);
        if (changed != 1) throw new ResponseStatusException(HttpStatus.CONFLICT, "INSUFFICIENT_BONUSES");
        long id = jdbc.queryForObject("""
                INSERT INTO bonus_activations(user_id, bonus_id, operation_id, start_date, end_date, multiplier)
                VALUES (?,?,?,?,?,?) RETURNING id
                """, Long.class, userId, bonusId, operationId, start, preview.endDate(),
                java.math.BigDecimal.valueOf(bonus.effectHundredths(), 2));
        // All economy writers hold the balance lock BEFORE acquiring day locks.
        // Recalculate existing days even if a UTC-tomorrow step upload arrived early.
        var days = jdbc.query("""
                SELECT step_date, step_count FROM daily_steps WHERE user_id=? AND step_date BETWEEN ? AND ?
                ORDER BY step_date FOR UPDATE
                """, (rs, row) -> new StoredDay(rs.getObject(1, LocalDate.class), rs.getInt(2)),
                userId, start, preview.endDate());
        for (var day : days) resources.credit(userId, day.date(), day.steps());
        // New schedule changes the resource snapshot even when no steps exist yet.
        jdbc.update("UPDATE resources SET resource_version=resource_version+1 WHERE user_id=?", userId);
        var activation = jdbc.queryForObject("SELECT " + ACTIVATION_FIELDS + " FROM bonus_activations a JOIN bonuses b ON b.id=a.bonus_id"
                + " WHERE a.id=?", (rs, row) -> mapActivation(rs), id);
        return new ActivationResult(activation, quantity(userId, bonusId), resources.snapshot(userId));
    }

    private record StoredDay(LocalDate date, int steps) {}
    public record Bonus(long id, String code, String name, String description, String bonusType,
                        int effectHundredths, int durationDays, String imageUrl, String rarity,
                        String rarityColor, int rarityOrder) {}
    public record OwnedBonus(Bonus bonus, int quantity) {}
    public record Inventory(LocalDate serverDate, String gameZone, List<OwnedBonus> bonuses, List<Activation> activations) {}
    public record Activation(long id, long bonusId, String bonusCode, UUID operationId,
                             LocalDate startDate, LocalDate endDate, int multiplierHundredths,
                             java.time.OffsetDateTime createdAt) {}
    public record Preview(LocalDate startDate, LocalDate endDate, int quantity, boolean overlaps,
                          boolean canActivate, String reason, LocalDate serverDate, String gameZone) {}
    public record ActivationResult(Activation activation, int remainingQuantity, ResourceService.Snapshot resourceSnapshot) {}
}
