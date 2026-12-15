#include <algorithm>
#include <array>
#include <chrono>
#include <cctype>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <random>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include <openssl/evp.h>

namespace fs = std::filesystem;

constexpr std::uintmax_t MAX_FILE_SIZE = 10 * 1024 * 1024;

struct FileType {
    std::string extension;
    std::string mime;
    std::vector<unsigned char> signature;
};

const std::vector<FileType> ALLOWED_TYPES = {
    {".txt", "text/plain", {}},
    {".pdf", "application/pdf", {'%', 'P', 'D', 'F', '-'}},
    {".png", "image/png",
        {0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a}},
    {".jpg", "image/jpeg", {0xff, 0xd8, 0xff}}
};

class UploadError : public std::runtime_error {
public:
    explicit UploadError(const std::string& message)
        : std::runtime_error(message) {}
};

class FileUploadSystem {

private:
    fs::path storageDirectory;

    static std::string lower(std::string value) {
        std::transform(
            value.begin(),
            value.end(),
            value.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::tolower(c));
            }
        );
        return value;
    }

    static std::string generateUUID() {
        static std::mt19937_64 generator(
            std::random_device{}()
        );

        std::uniform_int_distribution<unsigned int> distribution(
            0, 255
        );

        std::array<unsigned char, 16> bytes{};

        for (auto& byte : bytes) {
            byte = static_cast<unsigned char>(distribution(generator));
        }

        bytes[6] = (bytes[6] & 0x0f) | 0x40;
        bytes[8] = (bytes[8] & 0x3f) | 0x80;

        std::ostringstream output;
        output << std::hex << std::setfill('0');

        for (std::size_t i = 0; i < bytes.size(); ++i) {
            output << std::setw(2)
                   << static_cast<int>(bytes[i]);

            if (i == 3 || i == 5 || i == 7 || i == 9) {
                output << '-';
            }
        }

        return output.str();
    }

    static std::string sha256(
        const std::vector<unsigned char>& data
    ) {
        std::array<unsigned char, EVP_MAX_MD_SIZE> digest{};
        unsigned int digestLength = 0;

        EVP_MD_CTX* context = EVP_MD_CTX_new();

        if (!context) {
            throw UploadError("Unable to initialize SHA-256.");
        }

        bool success =
            EVP_DigestInit_ex(context, EVP_sha256(), nullptr) == 1 &&
            EVP_DigestUpdate(
                context,
                data.data(),
                data.size()
            ) == 1 &&
            EVP_DigestFinal_ex(
                context,
                digest.data(),
                &digestLength
            ) == 1;

        EVP_MD_CTX_free(context);

        if (!success) {
            throw UploadError("SHA-256 calculation failed.");
        }

        std::ostringstream output;
        output << std::hex << std::setfill('0');

        for (unsigned int i = 0; i < digestLength; ++i) {
            output << std::setw(2)
                   << static_cast<int>(digest[i]);
        }

        return output.str();
    }

    static std::string sanitizeFilename(
        const std::string& filename
    ) {
        if (
            filename.empty() ||
            filename.size() > 255 ||
            filename.find('\0') != std::string::npos
        ) {
            throw UploadError("Invalid filename.");
        }

        std::string name = filename;

        std::replace(
            name.begin(),
            name.end(),
            '\\',
            '/'
        );

        name = name.substr(name.find_last_of('/') == std::string::npos
            ? 0
            : name.find_last_of('/') + 1);

        for (char& c : name) {
            unsigned char value = static_cast<unsigned char>(c);

            if (
                !std::isalnum(value) &&
                c != '.' &&
                c != '_' &&
                c != '-'
            ) {
                c = '_';
            }
        }

        if (name.empty() || name == "." || name == "..") {
            throw UploadError("Invalid sanitized filename.");
        }

        return name;
    }

    static const FileType& findType(
        const std::string& filename
    ) {
        const std::string extension = lower(
            fs::path(filename).extension().string()
        );

        for (const auto& type : ALLOWED_TYPES) {
            if (type.extension == extension) {
                return type;
            }
        }

        throw UploadError("File extension is not permitted.");
    }

    static void validateContent(
        const std::vector<unsigned char>& data,
        const FileType& type,
        const std::string& declaredMime
    ) {
        if (data.empty() || data.size() > MAX_FILE_SIZE) {
            throw UploadError("Invalid file size.");
        }

        if (lower(declaredMime) != type.mime) {
            throw UploadError("MIME type mismatch.");
        }

        if (!type.signature.empty()) {
            if (data.size() < type.signature.size()) {
                throw UploadError("File signature is incomplete.");
            }

            if (!std::equal(
                type.signature.begin(),
                type.signature.end(),
                data.begin()
            )) {
                throw UploadError("File signature validation failed.");
            }
        }

        if (type.extension == ".txt") {
            for (unsigned char c : data) {
                if (c == 0) {
                    throw UploadError("Binary text content is not allowed.");
                }
            }

            // Reject malformed UTF-8 sequences.
            std::size_t i = 0;

            while (i < data.size()) {
                unsigned char c = data[i];

                std::size_t length = 0;

                if (c <= 0x7f) {
                    length = 1;
                } else if (c >= 0xc2 && c <= 0xdf) {
                    length = 2;
                } else if (c >= 0xe0 && c <= 0xef) {
                    length = 3;
                } else if (c >= 0xf0 && c <= 0xf4) {
                    length = 4;
                } else {
                    throw UploadError("Invalid UTF-8.");
                }

                if (i + length > data.size()) {
                    throw UploadError("Incomplete UTF-8 sequence.");
                }

                for (std::size_t j = 1; j < length; ++j) {
                    if ((data[i + j] & 0xc0) != 0x80) {
                        throw UploadError("Invalid UTF-8 continuation.");
                    }
                }

                if (length == 3) {
                    if (
                        (c == 0xe0 && data[i + 1] < 0xa0) ||
                        (c == 0xed && data[i + 1] >= 0xa0)
                    ) {
                        throw UploadError("Invalid UTF-8 code point.");
                    }
                }

                if (length == 4) {
                    if (
                        (c == 0xf0 && data[i + 1] < 0x90) ||
                        (c == 0xf4 && data[i + 1] >= 0x90)
                    ) {
                        throw UploadError("Invalid UTF-8 code point.");
                    }
                }

                i += length;
            }
        }
    }

public:
    explicit FileUploadSystem(
        const fs::path& directory = "object_storage"
    ) {
        storageDirectory = fs::absolute(directory);

        fs::create_directories(storageDirectory);

        if (fs::is_symlink(storageDirectory)) {
            throw UploadError("Storage directory cannot be a symlink.");
        }
    }

    void upload(
        const fs::path& source,
        const std::string& originalFilename,
        const std::string& declaredMime
    ) {
        if (
            fs::is_symlink(source) ||
            !fs::is_regular_file(source)
        ) {
            throw UploadError("Source must be a regular non-symlink file.");
        }

        const auto fileSize = fs::file_size(source);

        if (fileSize == 0 || fileSize > MAX_FILE_SIZE) {
            throw UploadError("Invalid source file size.");
        }

        const std::string safeName =
            sanitizeFilename(originalFilename);

        const FileType& type = findType(safeName);

        std::ifstream input(
            source,
            std::ios::binary
        );

        if (!input) {
            throw UploadError("Unable to open source file.");
        }

        std::vector<unsigned char> data(
            std::istreambuf_iterator<char>(input),
            std::istreambuf_iterator<char>()
        );

        if (data.size() != fileSize) {
            throw UploadError("Source file changed during reading.");
        }

        validateContent(data, type, declaredMime);

        const std::string checksum = sha256(data);
        const std::string id = generateUUID();

        const std::string objectKey = id + type.extension;

        const fs::path destination =
            storageDirectory / objectKey;

        const fs::path temporary =
            storageDirectory / (id + ".tmp");

        try {
            {
                std::ofstream output(
                    temporary,
                    std::ios::binary | std::ios::out
                );

                if (!output) {
                    throw UploadError("Cannot create temporary object.");
                }

                output.write(
                    reinterpret_cast<const char*>(data.data()),
                    static_cast<std::streamsize>(data.size())
                );

                output.flush();

                if (!output) {
                    throw UploadError("Object write failed.");
                }
            }

            // Hard-link publication fails if destination already exists.
            fs::create_hard_link(temporary, destination);
            fs::remove(temporary);

        } catch (...) {
            std::error_code ignored;
            fs::remove(temporary, ignored);
            throw;
        }

        const auto now = std::chrono::system_clock::now();

        const auto timestamp =
            std::chrono::system_clock::to_time_t(now);

        std::cout
            << "{\n"
            << "  \"upload_id\": \"" << id << "\",\n"
            << "  \"original_filename\": \"" << safeName << "\",\n"
            << "  \"object_key\": \"" << objectKey << "\",\n"
            << "  \"content_type\": \"" << declaredMime << "\",\n"
            << "  \"file_size\": " << data.size() << ",\n"
            << "  \"sha256\": \"" << checksum << "\",\n"
            << "  \"storage_location\": \""
            << destination.string() << "\",\n"
            << "  \"status\": \"COMPLETED\",\n"
            << "  \"uploaded_at_epoch\": " << timestamp << "\n"
            << "}\n";
    }
};

int main(int argc, char* argv[]) {

    if (argc < 4 || argc > 5) {
        std::cerr
            << "Usage: upload <source> <filename> <mime> [storage]\n";
        return 1;
    }

    try {
        const fs::path storage =
            argc == 5 ? argv[4] : "object_storage";

        FileUploadSystem system(storage);

        system.upload(
            argv[1],
            argv[2],
            argv[3]
        );

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "UPLOAD FAILED: "
            << error.what()
            << '\n';

        return 1;
    }
}
