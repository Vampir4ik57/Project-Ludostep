package com.ludostep.backend.controller;

import com.ludostep.backend.config.SecurityConfig;
import com.ludostep.backend.dto.DailyStepsResponse;
import com.ludostep.backend.service.DailyStepsService;
import java.time.LocalDate;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import static org.mockito.Mockito.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@WebMvcTest(DailyStepsController.class)
@Import(SecurityConfig.class)
class DailyStepsControllerTest {
    @Autowired MockMvc mvc;
    @MockitoBean DailyStepsService service;
    private static final String PATH = "/api/users/1/daily-steps/2025-01-01";
    private static final String BODY = "{\"stepCount\":100}";

    @Test void ownerCanSync() throws Exception {
        when(service.sync(1, LocalDate.of(2025, 1, 1), 100))
                .thenReturn(new DailyStepsResponse("2025-01-01", 150));
        mvc.perform(put(PATH).with(user("1")).with(csrf())
                .contentType("application/json").content(BODY))
                .andExpect(status().isOk()).andExpect(jsonPath("$.stepDate").value("2025-01-01"))
                .andExpect(jsonPath("$.stepCount").value(150));
        verify(service).sync(1, LocalDate.of(2025, 1, 1), 100);
    }
    @Test void anotherUserCannotSync() throws Exception {
        mvc.perform(put(PATH).with(user("2")).with(csrf())
                .contentType("application/json").content(BODY)).andExpect(status().isForbidden());
        verifyNoInteractions(service);
    }
    @Test void anonymousCannotSync() throws Exception {
        mvc.perform(put(PATH).with(csrf()).contentType("application/json").content(BODY))
                .andExpect(status().isUnauthorized());
        verifyNoInteractions(service);
    }
    @Test void missingCsrfRejected() throws Exception {
        mvc.perform(put(PATH).with(user("1")).contentType("application/json").content(BODY))
                .andExpect(status().isForbidden());
        verifyNoInteractions(service);
    }
    @Test void negativeCountRejected() throws Exception {
        mvc.perform(put(PATH).with(user("1")).with(csrf()).contentType("application/json")
                .content("{\"stepCount\":-1}")).andExpect(status().isBadRequest());
        verifyNoInteractions(service);
    }
    @Test void missingCountRejected() throws Exception {
        mvc.perform(put(PATH).with(user("1")).with(csrf()).contentType("application/json")
                .content("{}")).andExpect(status().isBadRequest());
        verifyNoInteractions(service);
    }
    @Test void invalidDateRejected() throws Exception {
        mvc.perform(put("/api/users/1/daily-steps/not-a-date").with(user("1")).with(csrf())
                .contentType("application/json").content(BODY)).andExpect(status().isBadRequest());
        verifyNoInteractions(service);
    }
}
