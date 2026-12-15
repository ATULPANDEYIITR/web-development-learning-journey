import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Instant;
import java.util.HexFormat;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

/**
 * Secure File Upload System
 * Java 17 implementation.
 *
 * Features:
 * - Multipart metadata processing boundary
 * - MIME and extension validation
 * - File signature verification
 * - Maximum upload size
 * - SHA-256 integrity verification
 * - UUID-based object keys
 * - Atomic object storage
 * - Safe filenames
 * - Symlink protection
 */

public class FileUploadSystem {

    private static final long MAX_FILE_SIZE =
            10L * 1024 * 1024;

    private record FileType(
            String mime,
            byte[] signature
    ) {}

    private static final Map<String, FileType> ALLOWED_TYPES =
            Map.of(
                    ".txt", new FileType(
                            "text/plain",
                            new byte[0]
                    ),
                    ".pdf", new FileType(
                            "application/pdf",
                            "%PDF-".getBytes(StandardCharsets.US_ASCII)
                    ),
                    ".png", new FileType(
                            "image/png",
                            new byte[]{
                                    (byte) 0x89,
                                    0x50, 0x4e, 0x47,
                                    0x0d, 0x0a, 0x1a, 0x0a
                            }
                    ),
                    ".jpg", new FileType(
                            "image/jpeg",
                            new byte[]{
                                    (byte) 0xff,
                                    (byte) 0xd8,
                                    (byte) 0xff
                            }
                    )
            );

    private final Path storageDirectory;

    public FileUploadSystem(Path storageDirectory)
            throws IOException {

        this.storageDirectory =
                storageDirectory.toAbsolutePath().normalize();

        if (Files.isSymbolicLink(this.storageDirectory)) {
            throw new IOException(
                    "Storage directory cannot be a symbolic link."
            );
        }

        Files.createDirectories(this.storageDirectory);
    }

    private static void validateParameters(
            String filename,
            String declaredMime
    ) {

        if (
                filename == null ||
                filename.isBlank() ||
                filename.length() > 255 ||
                filename.indexOf('\0') >= 0
        ) {
            throw new IllegalArgumentException(
                    "Invalid filename."
            );
        }

        if (
                declaredMime == null ||
                declaredMime.isBlank()
        ) {
            throw new IllegalArgumentException(
                    "MIME type is required."
            );
        }
    }

    private static String sanitizeFilename(String filename) {

        String normalized = filename.replace('\\', '/');

        String safe = normalized.substring(
                normalized.lastIndexOf('/') + 1
        );

        safe = safe.replaceAll(
                "[^a-zA-Z0-9._-]",
                "_"
        );

        if (
                safe.isEmpty() ||
                safe.equals(".") ||
                safe.equals("..")
        ) {
            throw new IllegalArgumentException(
                    "Invalid sanitized filename."
            );
        }

        return safe;
    }

    private static String getExtension(String filename) {

        int index = filename.lastIndexOf('.');

        if (index < 0) {
            throw new IllegalArgumentException(
                    "File extension is required."
            );
        }

        String extension = filename.substring(index)
                .toLowerCase(Locale.ROOT);

        if (!ALLOWED_TYPES.containsKey(extension)) {
            throw new IllegalArgumentException(
                    "File extension is not permitted."
            );
        }

        return extension;
    }

    private static void validateContent(
            byte[] data,
            String extension,
            String declaredMime
    ) {

        if (data.length == 0 || data.length > MAX_FILE_SIZE) {
            throw new IllegalArgumentException(
                    "Invalid file size."
            );
        }

        FileType type = ALLOWED_TYPES.get(extension);

        if (!type.mime().equalsIgnoreCase(declaredMime)) {
            throw new IllegalArgumentException(
                    "MIME type does not match extension."
            );
        }

        byte[] signature = type.signature();

        if (signature.length > 0) {

            if (data.length < signature.length) {
                throw new IllegalArgumentException(
                        "Incomplete file signature."
                );
            }

            for (int i = 0; i < signature.length; i++) {
                if (data[i] != signature[i]) {
                    throw new IllegalArgumentException(
                            "Invalid file signature."
                    );
                }
            }
        }

        if (extension.equals(".txt")) {

            for (byte value : data) {
                if (value == 0) {
                    throw new IllegalArgumentException(
                            "Binary content is not permitted."
                    );
                }
            }

            try {
                StandardCharsets.UTF_8.newDecoder()
                        .onMalformedInput(CodingErrorAction.REPORT)
                        .onUnmappableCharacter(CodingErrorAction.REPORT)
                        .decode(ByteBuffer.wrap(data));

            } catch (CharacterCodingException exception) {
                throw new IllegalArgumentException(
                        "Text file must contain valid UTF-8."
                );
            }
        }
    }

    private static String calculateSHA256(byte[] data)
            throws NoSuchAlgorithmException {

        MessageDigest digest =
                MessageDigest.getInstance("SHA-256");

        return HexFormat.of().formatHex(
                digest.digest(data)
        );
    }

    private static byte[] readBoundedFile(Path source)
            throws IOException {

        try (InputStream input = Files.newInputStream(
                source,
                StandardOpenOption.READ,
                LinkOption.NOFOLLOW_LINKS
        )) {

            byte[] data = input.readNBytes(
                    (int) MAX_FILE_SIZE + 1
            );

            if (data.length > MAX_FILE_SIZE) {
                throw new IllegalArgumentException(
                        "Maximum upload size exceeded."
                );
            }

            return data;
        }
    }

    public String upload(
            Path source,
            String originalFilename,
            String declaredMime
    ) throws IOException, NoSuchAlgorithmException {

        validateParameters(
                originalFilename,
                declaredMime
        );

        if (
                Files.isSymbolicLink(source) ||
                !Files.isRegularFile(
                        source,
                        LinkOption.NOFOLLOW_LINKS
                )
        ) {
            throw new IllegalArgumentException(
                    "Source must be a regular non-symbolic file."
            );
        }

        long initialSize = Files.size(source);

        if (
                initialSize <= 0 ||
                initialSize > MAX_FILE_SIZE
        ) {
            throw new IllegalArgumentException(
                    "Invalid source file size."
            );
        }

        String safeFilename =
                sanitizeFilename(originalFilename);

        String extension = getExtension(safeFilename);

        byte[] data = readBoundedFile(source);

        if (data.length != initialSize) {
            throw new IllegalArgumentException(
                    "Source file changed during reading."
            );
        }

        validateContent(
                data,
                extension,
                declaredMime
        );

        String checksum = calculateSHA256(data);

        String uploadId = UUID.randomUUID().toString();

        String objectKey = uploadId + extension;

        Path destination =
                storageDirectory.resolve(objectKey);

        Path temporary =
                storageDirectory.resolve(uploadId + ".tmp");

        try {

            Files.write(
                    temporary,
                    data,
                    StandardOpenOption.CREATE_NEW,
                    StandardOpenOption.WRITE
            );

            // Atomic move avoids exposing incomplete files.
            Files.move(
                    temporary,
                    destination,
                    StandardCopyOption.ATOMIC_MOVE
            );

        } catch (IOException exception) {

            Files.deleteIfExists(temporary);

            throw new IOException(
                    "Object storage operation failed.",
                    exception
            );
        }

        return """
                {
                  "upload_id": "%s",
                  "original_filename": "%s",
                  "object_key": "%s",
                  "content_type": "%s",
                  "file_size": %d,
                  "sha256": "%s",
                  "storage_location": "%s",
                  "status": "COMPLETED",
                  "uploaded_at": "%s"
                }
                """.formatted(
                uploadId,
                safeFilename,
                objectKey,
                declaredMime,
                data.length,
                checksum,
                destination,
                Instant.now()
        );
    }

    public static void main(String[] args) {

        if (args.length < 3 || args.length > 4) {
            System.err.println(
                    "Usage: java FileUploadSystem "
                            + "<source> <filename> <mime> [storage]"
            );

            System.exit(1);
        }

        try {

            Path storage = Paths.get(
                    args.length == 4
                            ? args[3]
                            : "object_storage"
            );

            FileUploadSystem system =
                    new FileUploadSystem(storage);

            String result = system.upload(
                    Paths.get(args[0]),
                    args[1],
                    args[2]
            );

            System.out.println(result);

        } catch (
                IOException |
                NoSuchAlgorithmException |
                IllegalArgumentException exception
        ) {

            System.err.println(
                    "UPLOAD FAILED: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
