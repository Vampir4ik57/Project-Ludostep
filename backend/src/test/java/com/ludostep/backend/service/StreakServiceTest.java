package com.ludostep.backend.service;

import java.time.LocalDate;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class StreakServiceTest {
    private static final LocalDate START = LocalDate.of(2026, 12, 1);
    private static final int GOAL = 10_000;

    @Test
    void allDaysCompletedExtendAnExistingStreakWithoutNeedingFreezes() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(2),
                Map.of(START, GOAL, START.plusDays(1), GOAL + 500,
                        START.plusDays(2), GOAL), GOAL);

        assertEquals(3, result.elapsedDays());
        assertEquals(0, result.missedDays());
        assertEquals(3, result.completedDays());
        assertEquals(3, result.trailingCompletedDays());
        assertEquals(3, result.completedBeforeFirstMiss());
    }

    @Test
    void anExistingStreakNeedsOneFreezeForEachMissedDay() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(3),
                Map.of(START, GOAL, START.plusDays(2), GOAL, START.plusDays(3), GOAL), GOAL);

        assertEquals(4, result.elapsedDays());
        assertEquals(1, result.missedDays());
        assertEquals(3, result.completedDays());
        assertEquals(1, result.completedBeforeFirstMiss());
        assertEquals(2, result.completedDays() - result.completedBeforeFirstMiss());
        assertEquals(2, result.trailingCompletedDays());
    }

    @Test
    void missedDaysBeforeTheFirstSuccessfulDayDoNotRequireFreezes() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(3),
                Map.of(START.plusDays(1), GOAL, START.plusDays(2), GOAL,
                        START.plusDays(3), GOAL), GOAL);

        assertEquals(1, result.missedDays());
        assertEquals(0, result.missedDaysAfterFirstCompleted());
        assertEquals(3, result.trailingCompletedDays());
    }

    @Test
    void aGapAfterTheFirstSuccessfulDayCanBreakANewStreak() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(3),
                Map.of(START, GOAL, START.plusDays(1), GOAL,
                        START.plusDays(3), GOAL), GOAL);

        assertEquals(1, result.missedDaysAfterFirstCompleted());
        assertEquals(2, result.completedBeforeFirstMissAfterStart());
        assertEquals(1, result.completedAfterFirstRelevantMiss());
        assertEquals(START.plusDays(2), result.firstMissAfterFirstCompleted());
    }

    @Test
    void successfulDaysAfterARelevantGapAreCountedWhenRestoring() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(4),
                Map.of(START, GOAL, START.plusDays(2), GOAL,
                        START.plusDays(3), GOAL, START.plusDays(4), GOAL), GOAL);

        assertEquals(1, result.missedDaysAfterFirstCompleted());
        assertEquals(1, result.completedBeforeFirstMissAfterStart());
        assertEquals(3, result.completedAfterFirstRelevantMiss());
        assertEquals(3, result.trailingCompletedDays());
    }

    @Test
    void noSuccessfulDayMeansThereIsNoStreakToProtect() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(2), Map.of(), GOAL);

        assertEquals(3, result.missedDays());
        assertEquals(0, result.missedDaysAfterFirstCompleted());
        assertEquals(0, result.trailingCompletedDays());
        assertNull(result.firstMissAfterFirstCompleted());
    }

    @Test
    void missingLastDayBreaksTheTrailingRun() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(2),
                Map.of(START, GOAL, START.plusDays(1), GOAL), GOAL);

        assertEquals(1, result.missedDays());
        assertEquals(2, result.completedDays());
        assertEquals(0, result.trailingCompletedDays());
    }

    @Test
    void absentStepRowsAreTreatedAsMissedDays() {
        var result = StreakService.summarizeDays(
                START, START.plusDays(1), Map.of(START, GOAL), GOAL);

        assertEquals(1, result.missedDays());
        assertEquals(1, result.completedDays());
        assertEquals(0, result.trailingCompletedDays());
    }
}
