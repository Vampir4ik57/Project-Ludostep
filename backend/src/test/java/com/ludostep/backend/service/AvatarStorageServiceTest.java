package com.ludostep.backend.service;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.web.server.ResponseStatusException;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.*;

class AvatarStorageServiceTest {

    @TempDir Path tempDir;

    @Test
    void storesAndReadsVerifiedPng() throws Exception {
        BufferedImage image = new BufferedImage(4, 4, BufferedImage.TYPE_INT_ARGB);
        ByteArrayOutputStream output = new ByteArrayOutputStream();
        ImageIO.write(image, "png", output);
        MockMultipartFile file = new MockMultipartFile("file", "avatar.png", "image/png", output.toByteArray());

        AvatarStorageService storage = new AvatarStorageService(tempDir.toString());
        String key = storage.store(file);
        AvatarStorageService.AvatarContent content = storage.read(key);

        assertTrue(key.endsWith(".png"));
        assertEquals("image/png", content.contentType());
        assertArrayEquals(output.toByteArray(), content.bytes());
    }

    @Test
    void refusesNonImageBytes() {
        AvatarStorageService storage = new AvatarStorageService(tempDir.toString());
        MockMultipartFile file = new MockMultipartFile("file", "avatar.png", "image/png", "not an image".getBytes());

        assertThrows(ResponseStatusException.class, () -> storage.store(file));
    }
}
