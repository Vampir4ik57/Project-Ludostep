
package com.ludostep.backend.repository;

import com.ludostep.backend.entity.User;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.data.jpa.test.autoconfigure.DataJpaTest;
import org.springframework.boot.jdbc.test.autoconfigure.AutoConfigureTestDatabase;
import org.springframework.test.context.ActiveProfiles;

import static org.junit.jupiter.api.Assertions.*;

@DataJpaTest
@AutoConfigureTestDatabase(
        replace = AutoConfigureTestDatabase.Replace.NONE
)
@ActiveProfiles("test")
class UserRepositoryTest {

    @Autowired
    private UserRepository userRepository;

    @Test
    void findById_shouldReturnUser_whenUserExists() {
        User user = createUser("TestUser");
        User savedUser = userRepository.saveAndFlush(user);

        var result = userRepository.findById(savedUser.getId());

        assertTrue(result.isPresent());
        assertEquals("TestUser", result.get().getDisplayName());
    }

    @Test
    void findByEmail_shouldReturnUser_whenUserExists() {
        User user = createUser("SearchUser");
        userRepository.saveAndFlush(user);

        var result = userRepository.findByEmail("test@example.com");

        assertTrue(result.isPresent());
        assertEquals("SearchUser", result.get().getDisplayName());
    }

    @Test
    void existsByEmail_shouldReturnTrue_whenUserExists() {
        User user = createUser("ExistingUser");
        userRepository.saveAndFlush(user);

        assertTrue(userRepository.existsByEmail("test@example.com"));
    }

    @Test
    void existsByEmail_shouldReturnFalse_whenUserDoesNotExist() {
        assertFalse(userRepository.existsByEmail("unknown@example.com"));
    }

    @Test
    void findByEmail_shouldReturnEmpty_whenUserDoesNotExist() {
        var result = userRepository.findByEmail("unknown@example.com");

        assertTrue(result.isEmpty());
    }

    private User createUser(String displayName) {
        User user = new User();
        user.setUsername(displayName.toLowerCase().replaceAll("[^a-z0-9]+", "-") + "-" + java.util.UUID.randomUUID());
        user.setDisplayName(displayName);
        user.setPasswordHash("test-password-hash");
        user.setEmail("test@example.com");
        return user;
    }
}
