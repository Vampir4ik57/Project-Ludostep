package com.ludostep.backend.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

import javax.imageio.ImageIO;
import javax.imageio.ImageReader;
import javax.imageio.stream.ImageInputStream;
import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.util.Iterator;
import java.util.Locale;
import java.util.UUID;

/** Stores verified avatar images outside the database. Only generated keys are persisted. */
@Service
public class AvatarStorageService {

    public static final long MAX_AVATAR_BYTES = 5L * 1024L * 1024L;
    private static final int MAX_DIMENSION = 4096;
    private static final long MAX_PIXELS = 16_000_000L;

    private final Path storageRoot;

    public AvatarStorageService(
            @Value("${ludostep.avatar.storage-dir:}") String configuredDirectory
    ) {
        String directory = configuredDirectory == null || configuredDirectory.isBlank()
                ? Path.of(System.getProperty("user.home"), ".ludostep", "avatars").toString()
                : configuredDirectory;
        this.storageRoot = Path.of(directory).toAbsolutePath().normalize();
    }

    public String store(MultipartFile file) {
        if (file == null || file.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar file is empty");
        }
        if (file.getSize() > MAX_AVATAR_BYTES) {
            throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE, "Avatar file is too large (max 5 MB)");
        }

        final byte[] bytes;
        try {
            bytes = file.getBytes();
        } catch (IOException exception) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Could not read avatar file", exception);
        }
        if (bytes.length == 0 || bytes.length > MAX_AVATAR_BYTES) {
            throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE, "Avatar file is too large (max 5 MB)");
        }

        ImageType type = validateImage(bytes);
        String storageKey = UUID.randomUUID() + type.extension();
        Path target = resolveKey(storageKey);
        Path temporary = null;

        try {
            Files.createDirectories(storageRoot);
            temporary = Files.createTempFile(storageRoot, "avatar-", ".upload");
            Files.write(temporary, bytes, StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING);
            try {
                Files.move(temporary, target, StandardCopyOption.ATOMIC_MOVE);
            } catch (AtomicMoveNotSupportedException exception) {
                Files.move(temporary, target, StandardCopyOption.REPLACE_EXISTING);
            }
            return storageKey;
        } catch (IOException exception) {
            if (temporary != null) {
                deleteQuietly(temporary);
            }
            throw new ResponseStatusException(HttpStatus.INTERNAL_SERVER_ERROR, "Could not store avatar", exception);
        }
    }

    public AvatarContent read(String storageKey) {
        Path file = resolveKey(storageKey);
        if (!Files.isRegularFile(file)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Avatar not found");
        }
        try {
            String contentType = storageKey.toLowerCase(Locale.ROOT).endsWith(".png")
                    ? "image/png"
                    : "image/jpeg";
            return new AvatarContent(Files.readAllBytes(file), contentType);
        } catch (IOException exception) {
            throw new ResponseStatusException(HttpStatus.INTERNAL_SERVER_ERROR, "Could not read avatar", exception);
        }
    }

    public void delete(String storageKey) {
        if (storageKey == null || storageKey.isBlank()) return;
        deleteQuietly(resolveKey(storageKey));
    }

    private ImageType validateImage(byte[] bytes) {
        try (ImageInputStream input = ImageIO.createImageInputStream(new ByteArrayInputStream(bytes))) {
            if (input == null) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar must be a valid JPEG or PNG image");
            }
            Iterator<ImageReader> readers = ImageIO.getImageReaders(input);
            if (!readers.hasNext()) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar must be a valid JPEG or PNG image");
            }

            ImageReader reader = readers.next();
            try {
                reader.setInput(input, true, true);
                String format = reader.getFormatName().toUpperCase(Locale.ROOT);
                ImageType type = switch (format) {
                    case "JPEG", "JPG" -> ImageType.JPEG;
                    case "PNG" -> ImageType.PNG;
                    default -> throw new ResponseStatusException(
                            HttpStatus.BAD_REQUEST, "Only JPEG and PNG avatars are supported");
                };

                int width = reader.getWidth(0);
                int height = reader.getHeight(0);
                if (width <= 0 || height <= 0 || width > MAX_DIMENSION || height > MAX_DIMENSION
                        || (long) width * height > MAX_PIXELS) {
                    throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar dimensions are too large");
                }

                BufferedImage decoded = reader.read(0);
                if (decoded == null) {
                    throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar image cannot be decoded");
                }
                decoded.flush();
                return type;
            } finally {
                reader.dispose();
            }
        } catch (IOException | RuntimeException exception) {
            if (exception instanceof ResponseStatusException responseStatusException) {
                throw responseStatusException;
            }
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Avatar image is invalid", exception);
        }
    }

    private Path resolveKey(String storageKey) {
        if (storageKey == null || !storageKey.matches("[0-9a-fA-F-]{36}\\.(jpg|png)")) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Avatar not found");
        }
        Path resolved = storageRoot.resolve(storageKey).normalize();
        if (!resolved.startsWith(storageRoot)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid avatar key");
        }
        return resolved;
    }

    private void deleteQuietly(Path path) {
        try {
            Files.deleteIfExists(path);
        } catch (IOException ignored) {
            // An orphaned file is harmless; it can be removed by a storage cleanup job.
        }
    }

    private enum ImageType {
        JPEG(".jpg"), PNG(".png");
        private final String extension;
        ImageType(String extension) { this.extension = extension; }
        String extension() { return extension; }
    }

    public record AvatarContent(byte[] bytes, String contentType) { }
}
