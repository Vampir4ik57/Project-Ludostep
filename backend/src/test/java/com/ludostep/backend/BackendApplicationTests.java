package com.ludostep.backend;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ApplicationContext;
import com.ludostep.backend.controller.DeveloperController;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

@SpringBootTest(properties = "ludostep.dev-mode=false")
@ActiveProfiles("test")
class BackendApplicationTests {

	@Autowired ApplicationContext context;

	@Test
	void contextLoads() {
	}

	@Test
	void developerEndpointIsDisabledWithoutOptIn() {
		assertTrue(context.getBeansOfType(DeveloperController.class).isEmpty());
	}

}
