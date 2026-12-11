package com.ludostep.backend.service;

import java.time.OffsetDateTime;
import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/** Server-owned cosmetic collection and equipped profile appearance. */
@Service
public class ProfileCosmeticsService {
    private final JdbcTemplate jdbc;

    public ProfileCosmeticsService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Transactional(readOnly = true)
    public CosmeticsResponse get(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_USER_ID");
        }

        List<Selection> selections = jdbc.query("""
                SELECT pc.selected_avatar_frame_id,
                       pc.selected_profile_background_id,
                       pc.selected_title_id,
                       frame.code AS selected_frame_code,
                       background.code AS selected_background_code,
                       title.code AS selected_title_code
                FROM users u
                LEFT JOIN user_profile_cosmetics pc ON pc.user_id = u.id
                LEFT JOIN items frame ON frame.id = pc.selected_avatar_frame_id
                LEFT JOIN items background ON background.id = pc.selected_profile_background_id
                LEFT JOIN items title ON title.id = pc.selected_title_id
                WHERE u.id = ?
                """, (rs, row) -> new Selection(
                rs.getObject("selected_avatar_frame_id", Long.class),
                rs.getObject("selected_profile_background_id", Long.class),
                rs.getObject("selected_title_id", Long.class),
                rs.getString("selected_frame_code"),
                rs.getString("selected_background_code"),
                rs.getString("selected_title_code")), userId);

        if (selections.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
        }

        List<OwnedCosmetic> owned = jdbc.query("""
                SELECT i.id, i.code, i.name, i.description, i.item_type, i.image_url,
                       ui.quantity, ui.obtained_at,
                       COALESCE(obtained_rarity.name, catalog_rarity.name) AS rarity_name,
                       COALESCE(obtained_rarity.color_code, catalog_rarity.color_code) AS rarity_color
                FROM user_inventory ui
                JOIN items i ON i.id = ui.item_id
                LEFT JOIN rarities obtained_rarity ON obtained_rarity.id = ui.obtained_rarity_id
                LEFT JOIN rarities catalog_rarity ON catalog_rarity.id = i.rarity_id
                WHERE ui.user_id = ?
                  AND ui.quantity > 0
                  AND i.item_type IN ('avatar_frame', 'profile_background', 'title')
                  AND i.is_active = TRUE
                ORDER BY CASE i.item_type
                    WHEN 'avatar_frame' THEN 1
                    WHEN 'profile_background' THEN 2
                    WHEN 'title' THEN 3 ELSE 4 END,
                    i.name
                """, (rs, row) -> new OwnedCosmetic(
                rs.getLong("id"), rs.getString("code"), rs.getString("name"),
                rs.getString("description"), rs.getString("item_type"), rs.getString("image_url"),
                rs.getInt("quantity"), rs.getString("rarity_name"), rs.getString("rarity_color"),
                rs.getObject("obtained_at", OffsetDateTime.class)), userId);

        Selection selection = selections.getFirst();
        return new CosmeticsResponse(
                selection.frameItemId(), selection.backgroundItemId(), selection.titleItemId(),
                selection.frameCode(), selection.backgroundCode(), selection.titleCode(), owned);
    }

    @Transactional
    public CosmeticsResponse update(long userId, SelectionRequest request) {
        if (userId <= 0 || request == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "COSMETICS_SELECTION_REQUIRED");
        }
        validateOwned(userId, request.frameItemId(), "avatar_frame");
        validateOwned(userId, request.backgroundItemId(), "profile_background");
        validateOwned(userId, request.titleItemId(), "title");

        jdbc.update("""
                INSERT INTO user_profile_cosmetics(
                    user_id, selected_avatar_frame_id, selected_profile_background_id,
                    selected_title_id, updated_at
                ) VALUES (?, ?, ?, ?, CURRENT_TIMESTAMP)
                ON CONFLICT (user_id) DO UPDATE SET
                    selected_avatar_frame_id = EXCLUDED.selected_avatar_frame_id,
                    selected_profile_background_id = EXCLUDED.selected_profile_background_id,
                    selected_title_id = EXCLUDED.selected_title_id,
                    updated_at = CURRENT_TIMESTAMP
                """, userId, request.frameItemId(), request.backgroundItemId(), request.titleItemId());

        return get(userId);
    }

    /** Update exactly one slot; an offline edit must not overwrite other slots. */
    @Transactional
    public CosmeticsResponse updateSlot(long userId, String slot, Long itemId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_USER_ID");
        }
        String column;
        String type;
        switch (slot) {
            case "frame" -> { column = "selected_avatar_frame_id"; type = "avatar_frame"; }
            case "background" -> { column = "selected_profile_background_id"; type = "profile_background"; }
            case "title" -> { column = "selected_title_id"; type = "title"; }
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "UNKNOWN_COSMETIC_SLOT");
        }
        validateOwned(userId, itemId, type);
        // The identifier is selected exclusively from the hard-coded whitelist above.
        jdbc.update("""
                INSERT INTO user_profile_cosmetics(user_id, %1$s, updated_at)
                VALUES (?, ?, CURRENT_TIMESTAMP)
                ON CONFLICT (user_id) DO UPDATE SET
                    %1$s = EXCLUDED.%1$s, updated_at = CURRENT_TIMESTAMP
                """.formatted(column), userId, itemId);
        return get(userId);
    }

    private void validateOwned(long userId, Long itemId, String expectedType) {
        if (itemId == null) return;
        Boolean owned = jdbc.queryForObject("""
                SELECT EXISTS(
                    SELECT 1
                    FROM user_inventory ui
                    JOIN items i ON i.id = ui.item_id
                    WHERE ui.user_id = ?
                      AND ui.item_id = ?
                      AND ui.quantity > 0
                      AND i.item_type = ?
                      AND i.is_active = TRUE
                )
                """, Boolean.class, userId, itemId, expectedType);
        if (!Boolean.TRUE.equals(owned)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT,
                    "COSMETIC_NOT_OWNED_OR_WRONG_TYPE");
        }
    }

    public record SelectionRequest(Long frameItemId, Long backgroundItemId, Long titleItemId) {}

    public record Selection(Long frameItemId, Long backgroundItemId, Long titleItemId,
                            String frameCode, String backgroundCode, String titleCode) {}

    public record OwnedCosmetic(long itemId, String code, String name, String description,
                                String itemType, String imageUrl, int quantity,
                                String rarity, String rarityColor, OffsetDateTime obtainedAt) {}

    public record CosmeticsResponse(Long selectedFrameItemId, Long selectedBackgroundItemId,
                                    Long selectedTitleItemId, String selectedFrameCode,
                                    String selectedBackgroundCode, String selectedTitleCode,
                                    List<OwnedCosmetic> ownedItems) {}
}
