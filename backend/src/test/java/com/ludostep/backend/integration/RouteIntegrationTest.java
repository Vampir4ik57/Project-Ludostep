package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import com.ludostep.backend.service.AchievementService;
import com.ludostep.backend.service.DailyStepsService;
import com.ludostep.backend.service.RouteService;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class RouteIntegrationTest {
    @Autowired UserRepository users;
    @Autowired RouteService routes;
    @Autowired DailyStepsService steps;
    @Autowired AchievementService achievements;
    @Autowired JdbcTemplate jdbc;
    @Autowired MockMvc mvc;
    private long userId;
    private static final LocalDate DATE = LocalDate.of(2025,1,1);

    private long account() {
        User u = new User();
        String name = "route-" + UUID.randomUUID();
        u.setUsername(name);
        u.setEmail(name + "@example.com");
        u.setPasswordHash("test-hash");
        return users.saveAndFlush(u).getId();
    }
    @BeforeEach void setup() { userId = account(); }
    private RouteService.Route selected(RouteService.Snapshot s) {
        return s.routes().stream().filter(RouteService.Route::selected).findFirst().orElseThrow();
    }
    private long secondRoute() {
        long id = jdbc.queryForObject("""
                INSERT INTO routes(name,route_type,total_distance,code,map_image_url,map_width,map_height,is_active)
                VALUES ('Test route','main',10,?,'assets/test.png',100,100,true) RETURNING id
                """, Long.class, "test-" + UUID.randomUUID());
        jdbc.update("""
                INSERT INTO points(route_id,name,point_order,distance_from_start,point_type,code,position_x,position_y)
                VALUES (?,'Start',1,0,'start','start',0,0),(?,'Finish',2,10,'finish','finish',1,1)
                """, id,id);
        return id;
    }
    @Test void defaultRouteAndDiary() {
        var s = routes.snapshot(userId);
        assertEquals(65,s.stepLengthCm());
        assertEquals("hobbiton_to_mount_doom",selected(s).code());
        assertEquals(0,selected(s).creditedSteps());
        assertEquals(19,s.points().size());
        assertEquals(80,s.points().stream().mapToInt(p -> p.pathGeometry().size()).sum());
        assertEquals(1,s.points().stream().filter(p -> p.unlockedAt()!=null).count());
        assertNotNull(s.points().getFirst().description());
        assertNotNull(s.points().getFirst().imageUrl());
        assertEquals("assets/routes/buckleberry_ferry.png", s.points().get(1).imageUrl());
        assertNull(s.points().get(1).description());
        assertNull(s.points().get(1).unlockedAt());
        assertNotNull(s.points().getLast().description());
        assertEquals("assets/routes/mount_doom.png",s.points().getLast().imageUrl());
        assertNull(s.points().getLast().unlockedAt());
        assertNull(s.points().get(1).description());
        assertTrue(s.days().isEmpty());
    }
    @Test void historicalStepsAndRetriesAreCountedOnce() {
        jdbc.update("INSERT INTO daily_steps(user_id,step_date,step_count) VALUES (?,?,?),(?,?,?)",
                userId,DATE,160000,userId,DATE.plusDays(1),13847);
        var s = routes.snapshot(userId);
        assertEquals(173847,selected(s).creditedSteps());
        assertEquals(0,new BigDecimal("113").compareTo(selected(s).progressDistance()));
        assertEquals(2,s.points().stream().filter(p -> p.unlockedAt()!=null).count());
        var visit = s.points().get(1).unlockedAt();
        steps.sync(userId,DATE,160000);
        steps.sync(userId,DATE,110000);
        assertEquals(173847,selected(routes.snapshot(userId)).creditedSteps());
        steps.sync(userId,DATE,161200);
        s=routes.snapshot(userId);
        assertEquals(175047,selected(s).creditedSteps());
        assertEquals(visit,s.points().get(1).unlockedAt());
        assertEquals(161200,s.days().getFirst().processedSteps());
        assertEquals(0,selected(routes.snapshot(account())).creditedSteps());
    }
    @Test void preservedDistanceAndCentimeterRemainder() {
        long id = routes.snapshot(userId).selectedRouteId();
        jdbc.update("UPDATE user_routes SET credited_steps=1200, progress_distance=1, distance_cm=100000 WHERE user_id=? AND route_id=?",userId,id);
        steps.sync(userId,DATE,1);
        assertEquals(100065,selected(routes.snapshot(userId)).distanceCm());
        steps.sync(userId,DATE,2);
        var r=selected(routes.snapshot(userId));
        assertEquals(100130,r.distanceCm());
        assertEquals(0,new BigDecimal("1.001").compareTo(r.progressDistance()));
        steps.sync(userId,DATE,2);
        assertEquals(100130,selected(routes.snapshot(userId)).distanceCm());
    }
    @Test void switchingSettlesOldTotalsAndLateStepsGoToNewSelection() {
        long first = routes.snapshot(userId).selectedRouteId();
        long second = secondRoute();
        jdbc.update("INSERT INTO daily_steps(user_id,step_date,step_count) VALUES (?,?,?)",userId,DATE,2400);
        var s = routes.select(userId,second);
        assertEquals(0,selected(s).creditedSteps());
        assertEquals(2400,s.routes().stream().filter(r -> r.id()==first).findFirst().orElseThrow().creditedSteps());
        steps.sync(userId,DATE,3600);
        steps.sync(userId,DATE,3600);
        assertEquals(1200,selected(routes.select(userId,second)).creditedSteps());
        assertEquals(2400,selected(routes.select(userId,first)).creditedSteps());
        steps.sync(userId,DATE.plusDays(1),1200);
        assertEquals(3600,selected(routes.snapshot(userId)).creditedSteps());
    }
    @Test void completionCapsProgressAndDoesNotTransferSurplus() {
        long finish = (2863L*100000+64)/65;
        steps.sync(userId,DATE,(int)finish-1);
        assertEquals("in_progress",selected(routes.snapshot(userId)).status());
        steps.sync(userId,DATE,(int)finish+5000);
        var s=routes.snapshot(userId);
        assertEquals("completed",selected(s).status());
        assertEquals(finish,selected(s).creditedSteps());
        assertEquals(19,s.points().stream().filter(p -> p.unlockedAt()!=null).count());
        assertNotNull(selected(s).completedAt());
        assertEquals(1,achievements.snapshot(userId).progress().mainQuests());
        steps.sync(userId,DATE.plusDays(1),2400);
        assertEquals(finish,selected(routes.snapshot(userId)).creditedSteps());
        assertEquals(0,selected(routes.select(userId,secondRoute())).creditedSteps());
    }
    @Test void apiRequiresOwnerAndCsrfAndRejectsUnknownRoute() throws Exception {
        String path="/api/users/"+userId+"/routes";
        long id=routes.snapshot(userId).selectedRouteId();
        long other=account();
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        mvc.perform(get(path).with(user(Long.toString(other)))).andExpect(status().isForbidden());
        mvc.perform(get(path).with(user(Long.toString(userId))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.selectedRouteId").value(id))
                .andExpect(jsonPath("$.points.length()").value(19));
        mvc.perform(put(path+"/selected/"+id).with(user(Long.toString(userId))))
                .andExpect(status().isForbidden());
        mvc.perform(put(path+"/selected/"+id).with(user(Long.toString(other))).with(csrf()))
                .andExpect(status().isForbidden());
        mvc.perform(put(path+"/selected/"+id).with(user(Long.toString(userId))).with(csrf()))
                .andExpect(status().isOk());
        mvc.perform(put(path+"/selected/0").with(user(Long.toString(userId))).with(csrf()))
                .andExpect(status().isNotFound());
    }
}
