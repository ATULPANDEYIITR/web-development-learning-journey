"use strict";

/**
 * Secure File Upload System
 * JavaScript implementation using Node.js built-in modules.
 *
 * Features:
 * - Multipart field validation at the processing boundary
 * - MIME and extension validation
 * - File signature verification
 * - Size restrictions
 * - SHA-256 checksums
 * - UUID object identifiers
 * - Atomic object storage
 * - Symlink protection
 * - Safe filenames
 */

const fs = require("node:fs/promises");
const path = require("node:path");
const crypto = require("node:crypto");

const MAX_FILE_SIZE = 10 * 1024 * 1024;

const ALLOWED_TYPES = {
    ".txt": {
        mime: "text/plain",
        signature: null
    },
    ".pdf": {
        mime: "application/pdf",
        signature: Buffer.from("%PDF-")
    },
    ".png": {
        mime: "image/png",
        signature: Buffer.from([
            0x89, 0x50, 0x4e, 0x47,
            0x0d, 0x0a, 0x1a, 0x0a
        ])
    },
    ".jpg": {
        mime: "image/jpeg",
        signature: Buffer.from([0xff, 0xd8, 0xff])
    }
};

class UploadError extends Error {
    constructor(message) {
        super(message);
        this.name = "UploadError";
    }
}

class FileUploadSystem {

    constructor(storageDirectory = "object_storage") {
        this.storageDirectory = path.resolve(storageDirectory);
    }

    async initialize() {
        await fs.mkdir(this.storageDirectory, {
            recursive: true,
            mode: 0o700
        });
    }

    sanitizeFilename(filename) {
        if (
            typeof filename !== "string" ||
            filename.length === 0 ||
            filename.length > 255 ||
            filename.includes("\0")
        ) {
            throw new UploadError("Invalid filename.");
        }

        const basename = path.posix.basename(
            filename.replaceAll("\\", "/")
        );

        const safe = basename.replace(
            /[^a-zA-Z0-9._-]/g,
            "_"
        );

        if (safe === "." || safe === ".." || !safe) {
            throw new UploadError("Invalid filename.");
        }

        return safe;
    }

    validateExtension(filename) {
        const extension = path.extname(filename).toLowerCase();

        if (!Object.hasOwn(ALLOWED_TYPES, extension)) {
            throw new UploadError("File extension is not allowed.");
        }

        return extension;
    }

    validateContent(buffer, extension, declaredMime) {
        if (!Buffer.isBuffer(buffer) || buffer.length === 0) {
            throw new UploadError("Empty or invalid file.");
        }

        if (buffer.length > MAX_FILE_SIZE) {
            throw new UploadError("Maximum upload size exceeded.");
        }

        const configuration = ALLOWED_TYPES[extension];

        if (declaredMime.toLowerCase() !== configuration.mime) {
            throw new UploadError("MIME type mismatch.");
        }

        if (configuration.signature) {
            const signature = configuration.signature;

            if (
                buffer.length < signature.length ||
                !buffer.subarray(0, signature.length).equals(signature)
            ) {
                throw new UploadError("Invalid file signature.");
            }
        }

        if (extension === ".txt") {
            if (buffer.includes(0)) {
                throw new UploadError("Binary content is not permitted.");
            }

            const text = new TextDecoder("utf-8", {
                fatal: true
            });

            try {
                text.decode(buffer);
            } catch {
                throw new UploadError("Text file must contain valid UTF-8.");
            }
        }
    }

    async upload(sourcePath, originalFilename, declaredMime) {
        if (
            typeof sourcePath !== "string" ||
            typeof declaredMime !== "string" ||
            !declaredMime.trim()
        ) {
            throw new UploadError("Invalid upload parameters.");
        }

        const source = path.resolve(sourcePath);

        const sourceInfo = await fs.lstat(source);

        if (
            sourceInfo.isSymbolicLink() ||
            !sourceInfo.isFile()
        ) {
            throw new UploadError(
                "Only regular non-symbolic files are permitted."
            );
        }

        if (
            sourceInfo.size === 0 ||
            sourceInfo.size > MAX_FILE_SIZE
        ) {
            throw new UploadError("Invalid file size.");
        }

        const safeFilename = this.sanitizeFilename(
            originalFilename
        );

        const extension = this.validateExtension(safeFilename);

        // Open without following symbolic links where supported.
        const handle = await fs.open(
            source,
            fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW
        );

        let buffer;

        try {
            const currentInfo = await handle.stat();

            if (!currentInfo.isFile()) {
                throw new UploadError("Invalid source file.");
            }

            if (
                currentInfo.size !== sourceInfo.size ||
                currentInfo.size > MAX_FILE_SIZE
            ) {
                throw new UploadError("Source file changed.");
            }

            buffer = await handle.readFile();

        } finally {
            await handle.close();
        }

        if (buffer.length !== sourceInfo.size) {
            throw new UploadError("Incomplete file read.");
        }

        this.validateContent(
            buffer,
            extension,
            declaredMime
        );

        const checksum = crypto
            .createHash("sha256")
            .update(buffer)
            .digest("hex");

        const uploadId = crypto.randomUUID();
        const objectKey = uploadId + extension;

        const destination = path.join(
            this.storageDirectory,
            objectKey
        );

        const temporary = path.join(
            this.storageDirectory,
            uploadId + ".tmp"
        );

        try {
            const output = await fs.open(
                temporary,
                "wx",
                0o600
            );

            try {
                await output.writeFile(buffer);
                await output.sync();
            } finally {
                await output.close();
            }

            // Exclusive publication prevents overwriting an object.
            await fs.link(temporary, destination);
            await fs.unlink(temporary);

        } catch (error) {
            await fs.unlink(temporary).catch(() => {});

            throw new UploadError(
                `Object storage failed: ${error.message}`
            );
        }

        return {
            upload_id: uploadId,
            original_filename: safeFilename,
            object_key: objectKey,
            content_type: declaredMime,
            file_size: buffer.length,
            sha256: checksum,
            storage_location: destination,
            status: "COMPLETED",
            uploaded_at: new Date().toISOString()
        };
    }
}

async function main() {
    const [, , source, filename, mime, storage] = process.argv;

    if (!source || !filename || !mime) {
        console.error(
            "Usage: node upload.js <source> <filename> <mime> [storage]"
        );
        process.exitCode = 1;
        return;
    }

    try {
        const system = new FileUploadSystem(
            storage || "object_storage"
        );

        await system.initialize();

        const result = await system.upload(
            source,
            filename,
            mime
        );

        console.log(JSON.stringify(result, null, 4));

    } catch (error) {
        console.error(JSON.stringify({
            status: "FAILED",
            error: error.message
        }, null, 4));

        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = {
    FileUploadSystem,
    UploadError
};
