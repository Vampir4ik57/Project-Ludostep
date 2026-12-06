package com.ludostep.backend.service;

import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

class ResourceServiceTest {
    @Test void roundsOnlyAfterMultiplier() {
        assertEquals(128, ResourceService.calculate(8550, 100, new BigDecimal("1.5")));
        assertEquals(171, ResourceService.calculate(8550, 100, new BigDecimal("2")));
        assertEquals(1, ResourceService.calculate(50, 100, new BigDecimal("2")));
    }
    @Test void noCarryBetweenDays() {
        assertEquals(0, ResourceService.calculate(99, 100, BigDecimal.ONE));
        assertEquals(0, ResourceService.calculate(99, 100, BigDecimal.ONE));
    }
}
