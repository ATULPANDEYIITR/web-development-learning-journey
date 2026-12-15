#!/usr/bin/env python3
"""
Secure File Upload System
Python 3 implementation.

Features:
- Upload metadata validation
- File extension and MIME validation
- File signature verification
- Maximum file size enforcement
- SHA-256 integrity verification
- UUID-based object storage
- Atomic file storage
- Filename sanitization
- Symlink protection
- Upload metadata reporting
"""

from __future__ import annotations

import argparse
import hashlib
import json
import mimetypes
import os
import re
import shutil
import sys
import uuid

from pathlib import Path
from datetime import datetime, timezone


MAX_FILE_SIZE = 10 * 1024 * 1024

ALLOWED_TYPES = {
    ".txt": {
        "mime": "text/plain",
        "signature": None,
    },
    ".pdf": {
        "mime": "application/pdf",
        "signature": b"%PDF-",
    },
    ".png": {
        "mime": "image/png",
        "signature": b"\x89PNG\r\n\x1a\n",
    },
    ".jpg": {
        "mime": "image/jpeg",
        "signature": b"\xff\xd8\xff",
    },
}

SAFE_FILENAME = re.compile(r"[^a-zA-Z0-9._-]")


class UploadError(Exception):
    """Raised when an upload violates security or validation rules."""


class FileUploadSystem:

    def __init__(self, storage_dir: str = "object_storage"):
        self.storage_dir = Path(storage_dir).resolve()
        self.storage_dir.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def sanitize_filename(filename: str) -> str:
        if not filename or len(filename) > 255:
            raise UploadError("Invalid filename length.")

        if "\x00" in filename:
            raise UploadError("Null bytes are not permitted.")

        filename = filename.replace("\\", "/").split("/")[-1]
        filename = SAFE_FILENAME.sub("_", filename)

        if filename in ("", ".", ".."):
            raise UploadError("Invalid filename.")

        return filename

    @staticmethod
    def validate_extension(filename: str) -> str:
        extension = Path(filename).suffix.lower()

        if extension not in ALLOWED_TYPES:
            raise UploadError("File extension is not permitted.")

        return extension

    @staticmethod
    def validate_source(source: Path) -> None:
        if source.is_symlink():
            raise UploadError("Symbolic links are not permitted.")

        if not source.exists() or not source.is_file():
            raise UploadError("Source must be an existing regular file.")

        if not os.access(source, os.R_OK):
            raise UploadError("Source file is not readable.")

    @staticmethod
    def calculate_hash(data: bytes) -> str:
        return hashlib.sha256(data).hexdigest()

    @staticmethod
    def validate_content(data: bytes, extension: str, declared_mime: str) -> None:
        if not data:
            raise UploadError("Empty files are not permitted.")

        if len(data) > MAX_FILE_SIZE:
            raise UploadError("Maximum file size exceeded.")

        expected = ALLOWED_TYPES[extension]["mime"]

        if declared_mime.lower() != expected:
            raise UploadError("Declared MIME type does not match extension.")

        signature = ALLOWED_TYPES[extension]["signature"]

        if signature is not None and not data.startswith(signature):
            raise UploadError("File signature validation failed.")

        if extension == ".txt":
            if b"\x00" in data:
                raise UploadError("Binary content is not permitted in text files.")

            try:
                data.decode("utf-8")
            except UnicodeDecodeError as exc:
                raise UploadError("Text file must contain valid UTF-8.") from exc

    def upload(
        self,
        source_path: str,
        original_filename: str,
        declared_mime: str,
    ) -> dict:

        source = Path(source_path).expanduser()

        self.validate_source(source)

        safe_name = self.sanitize_filename(original_filename)
        extension = self.validate_extension(safe_name)

        file_size = source.stat().st_size

        if file_size <= 0 or file_size > MAX_FILE_SIZE:
            raise UploadError("Invalid file size.")

        # Read the source once and validate the exact bytes being stored.
        with source.open("rb") as file:
            data = file.read(MAX_FILE_SIZE + 1)

        if len(data) != file_size:
            raise UploadError("File changed during reading.")

        self.validate_content(data, extension, declared_mime)

        checksum = self.calculate_hash(data)
        upload_id = str(uuid.uuid4())

        object_name = upload_id + extension
        destination = self.storage_dir / object_name
        temporary = self.storage_dir / (upload_id + ".tmp")

        try:
            with temporary.open("xb") as file:
                file.write(data)
                file.flush()
                os.fsync(file.fileno())

            # Atomic publication prevents partially uploaded objects.
            os.replace(temporary, destination)

        except OSError as exc:
            temporary.unlink(missing_ok=True)
            raise UploadError(f"Storage operation failed: {exc}") from exc

        return {
            "upload_id": upload_id,
            "original_filename": safe_name,
            "object_key": object_name,
            "content_type": declared_mime,
            "file_size": len(data),
            "sha256": checksum,
            "storage_location": str(destination),
            "status": "COMPLETED",
            "uploaded_at": datetime.now(timezone.utc).isoformat(),
        }


def main():
    parser = argparse.ArgumentParser(
        description="Secure file upload and object storage system."
    )

    parser.add_argument("source", help="Path to the source file")
    parser.add_argument("filename", help="Original multipart filename")
    parser.add_argument("mime", help="Declared multipart MIME type")

    parser.add_argument(
        "--storage",
        default="object_storage",
        help="Object storage directory",
    )

    args = parser.parse_args()

    try:
        system = FileUploadSystem(args.storage)

        result = system.upload(
            args.source,
            args.filename,
            args.mime,
        )

        print(json.dumps(result, indent=4))

    except (UploadError, OSError) as exc:
        print(json.dumps({
            "status": "FAILED",
            "error": str(exc),
        }), file=sys.stderr)

        sys.exit(1)


if __name__ == "__main__":
    main()
