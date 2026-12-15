# Secure File Upload System

## 1. Project overview

This project implements a secure file upload management system covering multipart upload processing, file validation, object storage, upload integrity, and access control.

The system accepts a file and its associated metadata, validates the uploaded content, generates a unique object identifier, calculates a SHA-256 checksum, and stores the file in a controlled storage location.

The project includes five independent implementations:

1. Python 3
2. JavaScript with Node.js
3. C++17
4. Java 17
5. PostgreSQL

Each programming-language implementation independently implements the upload-processing workflow.

## 2. Problem statement

File upload systems introduce several security and reliability risks:

- Unauthorized file types.
- MIME type spoofing.
- Malicious filenames.
- Directory traversal attacks.
- Oversized file uploads.
- Corrupted or incomplete uploads.
- File overwriting.
- Unauthorized file access.
- Inconsistent storage metadata.
- Upload interruptions and incomplete objects.

A secure upload system must validate files before publishing them to object storage.

The system should not trust the filename or MIME type supplied by a client.

It must independently inspect file content, enforce storage limits, generate unique object identifiers, and maintain file integrity information.

## 3. Supported file formats

The implementations support the following formats:

| Extension | MIME type | Validation |
|---|---|---|
| .txt | text/plain | UTF-8 and binary-content checks |
| .pdf | application/pdf | PDF signature |
| .png | image/png | PNG signature |
| .jpg | image/jpeg | JPEG signature |

Maximum permitted file size: 10 MB.

Empty files are rejected.

The extension and declared MIME type must match the configured file type.

The file signature must also match the expected format.

Signature checks are basic format validation, not complete file-format or malware analysis.

## 4. System architecture

The upload workflow consists of the following stages:

1. Receive multipart form fields.
2. Extract the uploaded file and metadata.
3. Validate the original filename.
4. Sanitize the filename.
5. Validate the extension.
6. Validate the declared MIME type.
7. Check the actual file signature.
8. Enforce the maximum file size.
9. Calculate the SHA-256 checksum.
10. Generate a unique UUID.
11. Write the object to temporary storage.
12. Atomically publish the completed object.
13. Return upload metadata.

### Architecture diagram

    Client
      |
      v
    Multipart Form
      |
      v
    Upload Processing Layer
      |
      v
    Filename Validation
      |
      v
    MIME and Signature Validation
      |
      v
    File Size Validation
      |
      v
    SHA-256 Calculation
      |
      v
    UUID Generation
      |
      v
    Temporary Object Storage
      |
      v
    Atomic Object Publication
      |
      v
    Upload Metadata Response
      |
      v
    PostgreSQL Metadata Database

## 5. Multipart form processing

Multipart form submissions allow clients to transmit files and associated metadata through HTTP requests.

A typical request contains:

- A file field.
- An original filename.
- A declared content type.
- Optional upload metadata.

Example HTTP request:

    POST /api/uploads HTTP/1.1
    Content-Type: multipart/form-data; boundary=UploadBoundary

    --UploadBoundary
    Content-Disposition: form-data; name="file"; filename="report.pdf"
    Content-Type: application/pdf

    [Binary file content]
    --UploadBoundary--

The supplied implementations implement the upload-processing layer after multipart fields have been extracted.

They are executable file-processing programs, not complete HTTP servers or multipart parsers.

For production HTTP integration, use a maintained multipart parser with streaming support, request-size limits, and temporary-file management.

Do not manually trust multipart headers.

## 6. File validation

### Filename validation

The system rejects:

- Empty filenames.
- Excessively long filenames.
- Null bytes.
- Unsupported extensions.
- Invalid sanitized filenames.

Path separators are removed from the original filename.

The stored object identifier is generated independently of the original filename.

### MIME validation

The client-provided MIME type is checked against the configured extension.

For example:

    report.pdf -> application/pdf
    image.png  -> image/png
    document.txt -> text/plain

A mismatch results in upload rejection.

### File signature validation

The system checks the initial bytes of the uploaded file.

| Format | Signature |
|---|---|
| PDF | %PDF- |
| PNG | 89 50 4E 47 0D 0A 1A 0A |
| JPEG | FF D8 FF |

Text files are checked for null bytes and valid UTF-8 encoding.

These checks prevent several basic file-type spoofing attempts.

They do not guarantee that a document is harmless or fully compliant with its format specification.

### File size validation

The maximum permitted size is:

    10 * 1024 * 1024 = 10,485,760 bytes

The system rejects empty files and files exceeding the limit.

The file is read with a bounded operation to avoid accepting oversized content.

## 7. Object storage

The implementations use local filesystem storage as an object-storage demonstration.

The generated object identifier follows this pattern:

    UUID.extension

Example:

    550e8400-e29b-41d4-a716-446655440000.pdf

The original filename is retained as metadata rather than used as the physical storage path.

This prevents users from controlling storage paths.

### Storage workflow

The upload is first written to a temporary object.

After the write completes, the system publishes the object using an atomic or exclusive filesystem operation.

This reduces the risk of exposing partially written files.

Production deployments can replace local filesystem storage with:

- Amazon S3
- Azure Blob Storage
- Google Cloud Storage
- MinIO
- Other S3-compatible object storage systems

For cloud storage, use private buckets, restricted service identities, server-side encryption, and appropriately scoped upload permissions.

## 8. File integrity

Every uploaded object receives a SHA-256 checksum.

The checksum is calculated using the actual file bytes.

Example:

    SHA256(file_contents)

The resulting hexadecimal checksum is stored with the upload metadata.

This supports:

- Integrity verification.
- Duplicate detection.
- Corruption detection.
- Storage consistency checks.
- Audit operations.

A checksum does not establish that a file is safe.

Malware scanning and content-disarm procedures should be implemented separately.

## 9. Security considerations

### Directory traversal protection

Original filenames are sanitized.

Storage keys are generated using UUIDs.

Client-supplied filenames never determine the destination directory.

### MIME spoofing protection

The declared MIME type is compared against the extension and file signature.

### Symlink protection

The implementations reject symbolic-link source files.

Filesystem access must still be restricted because filesystem-level race conditions and hostile storage-directory changes require additional operating-system controls.

### File overwrite protection

Unique identifiers prevent ordinary filename collisions.

The storage layer also uses exclusive publication operations where supported.

### Access control

The PostgreSQL implementation includes:

- File ownership metadata.
- Row-level security.
- Session ownership checks.
- Upload lifecycle restrictions.
- Soft deletion.

Authenticated user identities must come from trusted server-side authentication.

The database owner or a privileged database role can bypass ordinary row-level security unless appropriately restricted. Production deployments should use non-owner application roles and consider `FORCE ROW LEVEL SECURITY`.

### Malware protection

The project does not include a malware scanner.

A production deployment should quarantine uploaded objects until scanning succeeds.

A file should not become downloadable merely because its signature and MIME type are valid.

### Additional production controls

- HTTPS/TLS.
- Authentication and authorization.
- Rate limiting.
- Request-size limits.
- Malware scanning.
- Private object storage.
- Short-lived signed download URLs.
- Encryption at rest.
- Audit logging.
- Retention policies.
- Upload quotas.
- Monitoring and alerting.

## 10. Implementation details

### Python

Uses:

- pathlib for filesystem management.
- hashlib for SHA-256.
- uuid for object identifiers.
- argparse for command-line arguments.
- json for metadata output.

The implementation uses bounded reads and atomic replacement.

### JavaScript

Uses Node.js built-in modules:

- fs/promises
- path
- crypto

It uses asynchronous filesystem operations, UUID generation, cryptographic hashing, and exclusive object publication.

### C++17

Uses:

- std::filesystem for storage operations.
- std::ifstream and std::ofstream for binary files.
- std::vector for file buffers.
- OpenSSL EVP for SHA-256.
- C++17 exception handling.

OpenSSL is an external dependency for this implementation.

### Java 17

Uses:

- java.nio.file for filesystem operations.
- java.security.MessageDigest for SHA-256.
- java.util.UUID for unique identifiers.
- HexFormat for hexadecimal checksums.
- Records for file-type metadata.

### PostgreSQL

Provides:

- Allowed file type configuration.
- Multipart upload sessions.
- Upload part metadata.
- Uploaded file records.
- Validation audit logs.
- Status transition enforcement.
- File metadata validation.
- Row-level security.
- Expired-session cleanup.
- Indexes for common queries.

PostgreSQL stores metadata and upload-part references, not the binary file contents.

The application must coordinate object storage and database transactions. A database transaction cannot automatically roll back a completed filesystem or cloud-storage operation.

## 11. Execution instructions

### Python 3

Save the first implementation as:

    upload.py

Run:

    python upload.py sample.pdf report.pdf application/pdf

Specify an alternate storage directory:

    python upload.py sample.pdf report.pdf application/pdf --storage uploads

Example output fields:

    upload_id
    original_filename
    object_key
    content_type
    file_size
    sha256
    storage_location
    status
    uploaded_at

### JavaScript

Save the second implementation as:

    upload.js

Install Node.js 18 or later.

Run:

    node upload.js sample.pdf report.pdf application/pdf

With custom storage:

    node upload.js sample.pdf report.pdf application/pdf uploads

No external npm packages are required.

### C++17

Save the third implementation as:

    upload.cpp

Install a C++17-compatible compiler and OpenSSL development libraries.

Compile on Linux:

    g++ -std=c++17 -O2 upload.cpp -o upload -lcrypto

Run:

    ./upload sample.pdf report.pdf application/pdf

With custom storage:

    ./upload sample.pdf report.pdf application/pdf uploads

### Java 17

Save the fourth implementation as:

    FileUploadSystem.java

Compile:

    javac FileUploadSystem.java

Run:

    java FileUploadSystem sample.pdf report.pdf application/pdf

With custom storage:

    java FileUploadSystem sample.pdf report.pdf application/pdf uploads

### PostgreSQL

Save the fifth implementation as:

    upload_system.sql

Create a database:

    createdb secure_uploads

Execute:

    psql -d secure_uploads -f upload_system.sql

Verify the allowed file types:

    SELECT *
    FROM file_upload.allowed_file_types;

Check upload statistics:

    SELECT
        status,
        COUNT(*)
    FROM file_upload.upload_sessions
    GROUP BY status;

## 12. Validation and testing

The following test cases should be used to verify the upload workflow.

| Test case | Expected result |
|---|---|
| Valid PDF | Accepted |
| Valid PNG | Accepted |
| Valid JPEG | Accepted |
| Valid UTF-8 text | Accepted |
| Unsupported extension | Rejected |
| Empty file | Rejected |
| File larger than 10 MB | Rejected |
| MIME mismatch | Rejected |
| Incorrect PDF signature | Rejected |
| Incorrect PNG signature | Rejected |
| Binary content in text file | Rejected |
| Invalid UTF-8 text | Rejected |
| Filename containing path traversal | Sanitized |
| Symbolic-link source | Rejected |
| Unreadable source | Rejected |
| Duplicate object identifier | Publication rejected |
| Invalid upload status transition | Database rejects transition |
| Expired upload session | Completion rejected |

### Example test files

Create a valid text file:

    echo "Secure upload test" > sample.txt

Upload it:

    python upload.py sample.txt sample.txt text/plain

Create a minimal PDF-signature test file:

    printf '%%PDF-1.4\nUpload test\n' > sample.pdf

Upload it:

    python upload.py sample.pdf sample.pdf application/pdf

Create an invalid file:

    echo "Not a PDF" > invalid.pdf

Attempt upload:

    python upload.py invalid.pdf invalid.pdf application/pdf

The invalid PDF should be rejected because its file signature does not match.

These tests verify basic validation behavior, not complete PDF, PNG, or JPEG structural correctness.

## 13. Complexity analysis

Let:

- N = uploaded file size in bytes.
- M = number of registered upload records.
- P = number of multipart chunks.

| Operation | Time complexity |
|---|---|
| Filename validation | O(F), where F is filename length |
| Extension validation | O(1) |
| MIME validation | O(1) |
| File signature validation | O(1) |
| Text UTF-8 validation | O(N) |
| SHA-256 calculation | O(N) |
| File reading | O(N) |
| File storage | O(N) |
| Upload metadata insertion | O(log M) with indexed storage |
| Upload part lookup | O(log P) with indexing |
| UUID generation | O(1) |

Overall upload processing:

    O(N)

The implementation reads each file into memory, so its memory complexity is:

    O(N)

For production systems supporting large files, streaming uploads should replace whole-file buffering.

Multipart chunk processing can reduce peak memory consumption to:

    O(C)

Where C is the configured chunk buffer size.

## 14. Technical limitations

This project is a secure upload-processing foundation rather than a complete production HTTP service.

The following capabilities require additional application-layer integration:

- Actual multipart HTTP parsing.
- Authentication and session management.
- Malware scanning.
- Cloud object storage SDK integration.
- Resumable multipart upload orchestration.
- Signed download URLs.
- Download authorization.
- Distributed upload coordination.
- Background cleanup workers.
- Database-to-storage reconciliation.

The PostgreSQL implementation records multipart parts and provides session lifecycle management. The standalone language implementations demonstrate complete single-file processing rather than distributed multipart orchestration.

The implementations use local storage to remain independently executable without requiring cloud credentials.

For production use, combine the upload processor with a streaming HTTP server, private object storage, a malware-scanning service, and an authenticated metadata database.

## 15. Expected outcomes

After successful execution, the system should:

1. Accept valid files.
2. Reject invalid or oversized files.
3. Prevent basic filename-based path traversal.
4. Validate file signatures and MIME declarations.
5. Generate unique object identifiers.
6. Store objects independently of original filenames.
7. Calculate SHA-256 checksums.
8. Publish complete objects without exposing partial writes.
9. Return structured upload metadata.
10. Support persistent upload metadata and access-control policies through PostgreSQL.

The five implementations provide a foundation for building secure file upload services across Python, JavaScript, C++17, Java 17, and PostgreSQL.
