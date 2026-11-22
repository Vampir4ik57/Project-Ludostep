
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
        assertEquals("TestUser", result.get().getUsername());
    }

    @Test
    void findByUsername_shouldReturnUser_whenUserExists() {
        User user = createUser("SearchUser");
        userRepository.saveAndFlush(user);

        var result = userRepository.findByUsername("SearchUser");

        assertTrue(result.isPresent());
        assertEquals("SearchUser", result.get().getUsername());
    }

    @Test
    void existsByUsername_shouldReturnTrue_whenUserExists() {
        User user = createUser("ExistingUser");
        userRepository.saveAndFlush(user);

        assertTrue(userRepository.existsByUsername("ExistingUser"));
    }

    @Test
    void existsByUsername_shouldReturnFalse_whenUserDoesNotExist() {
        assertFalse(userRepository.existsByUsername("UnknownUser"));
    }

    @Test
    void findByUsername_shouldReturnEmpty_whenUserDoesNotExist() {
        var result = userRepository.findByUsername("UnknownUser");

        assertTrue(result.isEmpty());
    }

    private User createUser(String username) {
        User user = new User();
        user.setUsername(username);
        user.setPasswordHash("test-password-hash");
        user.setEmail("test@example.com");
        return user;
    }
}
