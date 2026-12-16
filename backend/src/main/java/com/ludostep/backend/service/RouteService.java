package com.ludostep.backend.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class RouteService {
    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final int stepLengthCm;

    public RouteService(JdbcTemplate jdbc, ResourceService resources,
            @Value("${ludostep.steps.length-cm:65}") int stepLengthCm) {
        if (stepLengthCm <= 0) throw new IllegalArgumentException("Invalid step length");
        this.jdbc = jdbc;
        this.resources = resources;
        this.stepLengthCm = stepLengthCm;
    }

    // All entry points take the same per-user lock as DailyStepsService BEFORE
    // reading daily totals or changing selection. No client-supplied distance.
    @Transactional
    public void reconcile(long userId) {
        lock(userId);
        reconcileLocked(userId);
    }

    @Transactional
    public Snapshot snapshot(long userId) {
        lock(userId);
        reconcileLocked(userId);
        return readSnapshot(userId);
    }

    @Transactional
    public Snapshot select(long userId, long routeId) {
        lock(userId);
        if (routeId <= 0 || !Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS(SELECT 1 FROM routes WHERE id=? AND is_active)", Boolean.class, routeId))) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "ROUTE_NOT_FOUND");
        }
        // Settle all known daily totals against the OLD selection first.
        reconcileLocked(userId);
        jdbc.update("UPDATE user_routes SET is_selected=false WHERE user_id=? AND is_selected AND route_id<>?", userId, routeId);
        selectLocked(userId, routeId);
        reconcileLocked(userId);
        return readSnapshot(userId);
    }

    private void lock(long userId) {
        if (userId <= 0 || !Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS(SELECT 1 FROM users WHERE id=?)", Boolean.class, userId))) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
        }
        resources.lockBalance(userId);
    }

    private void selectLocked(long userId, long routeId) {
        jdbc.update("""
                INSERT INTO user_routes(user_id,route_id,is_selected,status,started_at)
                VALUES (?, ?, true, 'in_progress', CURRENT_TIMESTAMP)
                ON CONFLICT (user_id,route_id) DO UPDATE SET is_selected=true,
                    status=CASE WHEN user_routes.status='completed' THEN 'completed' ELSE 'in_progress' END,
                    started_at=COALESCE(user_routes.started_at,CURRENT_TIMESTAMP)
                """, userId, routeId);
    }

    private void reconcileLocked(long userId) {
        var selected = jdbc.query("""
                SELECT ur.route_id FROM user_routes ur JOIN routes r ON r.id=ur.route_id
                WHERE ur.user_id=? AND ur.is_selected AND r.is_active
                """, (rs, row) -> rs.getLong(1), userId);
        if (selected.isEmpty()) {
            var defaults = jdbc.query("SELECT id FROM routes WHERE is_default AND is_active", (rs,row) -> rs.getLong(1));
            if (defaults.isEmpty()) throw new IllegalStateException("No active default route; apply V18");
            jdbc.update("UPDATE user_routes SET is_selected=false WHERE user_id=? AND is_selected", userId);
            selectLocked(userId, defaults.getFirst());
            selected = defaults;
        }
        long routeId = selected.getFirst();
        var progress = jdbc.queryForObject("""
                SELECT ur.credited_steps, ur.status, r.total_distance, ur.distance_cm
                FROM user_routes ur JOIN routes r ON r.id=ur.route_id
                WHERE ur.user_id=? AND ur.route_id=?
                """, (rs,row) -> new Progress(rs.getLong(1), rs.getString(2), rs.getBigDecimal(3), rs.getLong(4)), userId, routeId);
        // Global per-day high-water mark, including steps after completion.
        long delta = jdbc.queryForObject("""
                SELECT COALESCE(SUM(GREATEST(d.step_count-COALESCE(a.processed_steps,0),0)),0)
                FROM daily_steps d LEFT JOIN daily_route_accruals a USING(user_id,step_date)
                WHERE d.user_id=?
                """, Long.class, userId);
        jdbc.update("""
                INSERT INTO daily_route_accruals(user_id,step_date,processed_steps)
                SELECT user_id,step_date,step_count FROM daily_steps WHERE user_id=?
                ON CONFLICT (user_id,step_date) DO UPDATE SET
                    processed_steps=EXCLUDED.processed_steps, updated_at=CURRENT_TIMESTAMP
                WHERE daily_route_accruals.processed_steps<EXCLUDED.processed_steps
                """, userId);
        if (!"completed".equals(progress.status())) {
            long limit = progress.total().movePointRight(5).longValueExact();
            long previous = Math.min(progress.distanceCm(), limit);
            long accepted = Math.min(delta, (limit - previous + stepLengthCm - 1) / stepLengthCm);
            long credited = Math.addExact(progress.steps(), accepted);
            long distanceCm = previous + Math.min(limit - previous, Math.multiplyExact(accepted, (long) stepLengthCm));
            boolean complete = distanceCm >= limit;
            BigDecimal distance = BigDecimal.valueOf(distanceCm, 5).setScale(3, RoundingMode.DOWN);
            jdbc.update("""
                    UPDATE user_routes SET credited_steps=?, distance_cm=?, progress_distance=?, status=?,
                        completed_at=CASE WHEN ? THEN COALESCE(completed_at,CURRENT_TIMESTAMP) ELSE NULL END
                    WHERE user_id=? AND route_id=?
                    """, credited, distanceCm, distance, complete ? "completed" : "in_progress", complete, userId, routeId);
        }
        // Store first confirmed visit time; never grant a reward here.
        jdbc.update("""
                INSERT INTO unlocked_points(user_id,point_id)
                SELECT ur.user_id,p.id FROM user_routes ur JOIN points p ON p.route_id=ur.route_id
                WHERE ur.user_id=? AND ur.route_id=? AND p.distance_from_start<=ur.progress_distance
                ON CONFLICT (user_id,point_id) DO NOTHING
                """, userId, routeId);
    }

    private Snapshot readSnapshot(long userId) {
        var routes = jdbc.query("""
                SELECT r.id,r.code,r.name,r.description,r.route_type,r.total_distance,r.cover_image_url,
                    r.map_image_url,r.map_width,r.map_height,r.is_default,
                    COALESCE(ur.is_selected,false) AS selected, COALESCE(ur.credited_steps,0) AS steps,
                    COALESCE(ur.distance_cm,0) AS distance_cm, COALESCE(ur.progress_distance,0) AS distance, COALESCE(ur.status,'unlocked') AS status,
                    ur.started_at,ur.completed_at
                FROM routes r LEFT JOIN user_routes ur ON ur.route_id=r.id AND ur.user_id=?
                WHERE r.is_active ORDER BY r.is_default DESC,r.id
                """, (rs,row) -> new Route(rs.getLong("id"),rs.getString("code"),rs.getString("name"),
                rs.getString("description"),rs.getString("route_type"),rs.getBigDecimal("total_distance"),
                rs.getString("cover_image_url"),rs.getString("map_image_url"),rs.getInt("map_width"),rs.getInt("map_height"),
                rs.getBoolean("is_default"),rs.getBoolean("selected"),rs.getLong("steps"),rs.getLong("distance_cm"),rs.getBigDecimal("distance"),
                rs.getString("status"),rs.getObject("started_at",OffsetDateTime.class),rs.getObject("completed_at",OffsetDateTime.class)), userId);
        long selected = routes.stream().filter(Route::selected).findFirst().orElseThrow().id();
        var geometry = new HashMap<Long,List<Coordinate>>();
        jdbc.query("""
                SELECT p.id,(b.value->>'x')::numeric AS x,(b.value->>'y')::numeric AS y
                FROM points p JOIN routes r ON r.id=p.route_id
                CROSS JOIN LATERAL jsonb_array_elements(p.path_geometry) WITH ORDINALITY AS b(value,ord)
                WHERE r.is_active ORDER BY p.id,b.ord
                """, rs -> {
            geometry.computeIfAbsent(rs.getLong("id"), ignored -> new ArrayList<>())
                    .add(new Coordinate(rs.getBigDecimal("x"),rs.getBigDecimal("y")));
        });
        var points = jdbc.query("""
                SELECT p.id,p.route_id,p.code,p.name,p.point_order,p.point_type,p.distance_from_start,
                    p.position_x,p.position_y,up.unlocked_at,
                    CASE WHEN up.point_id IS NOT NULL THEN p.description END AS description,
                    CASE WHEN up.point_id IS NOT NULL THEN p.image_url END AS image_url
                FROM points p JOIN routes r ON r.id=p.route_id
                LEFT JOIN unlocked_points up ON up.point_id=p.id AND up.user_id=?
                WHERE r.is_active ORDER BY p.route_id,p.point_order
                """, (rs,row) -> new Point(rs.getLong("id"),rs.getLong("route_id"),rs.getString("code"),
                rs.getString("name"),rs.getInt("point_order"),rs.getString("point_type"),rs.getBigDecimal("distance_from_start"),
                rs.getBigDecimal("position_x"),rs.getBigDecimal("position_y"),
                List.copyOf(geometry.getOrDefault(rs.getLong("id"),List.of())),rs.getObject("unlocked_at",OffsetDateTime.class),
                rs.getString("description"),rs.getString("image_url")), userId);
        var days = jdbc.query("SELECT step_date,processed_steps FROM daily_route_accruals WHERE user_id=? ORDER BY step_date",
                (rs,row) -> new Day(rs.getString(1),rs.getInt(2)), userId);
        return new Snapshot(selected,stepLengthCm,List.copyOf(routes),List.copyOf(points),List.copyOf(days));
    }

    private record Progress(long steps,String status,BigDecimal total,long distanceCm) {}
    public record Coordinate(BigDecimal x,BigDecimal y) {}
    public record Day(String stepDate,int processedSteps) {}
    public record Route(long id,String code,String name,String description,String routeType,BigDecimal totalDistance,
            String coverImageUrl,String mapImageUrl,int mapWidth,int mapHeight,boolean defaultRoute,boolean selected,
            long creditedSteps,long distanceCm,BigDecimal progressDistance,String status,OffsetDateTime startedAt,OffsetDateTime completedAt) {}
    public record Point(long id,long routeId,String code,String name,int pointOrder,String pointType,BigDecimal distanceFromStart,
            BigDecimal positionX,BigDecimal positionY,List<Coordinate> pathGeometry,OffsetDateTime unlockedAt,String description,String imageUrl) {}
    public record Snapshot(long selectedRouteId,int stepLengthCm,List<Route> routes,List<Point> points,List<Day> days) {}
}
