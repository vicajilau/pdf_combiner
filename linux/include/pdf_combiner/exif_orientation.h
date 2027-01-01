// Reads the EXIF orientation of JPEG images and applies it to their pixels, as
// stb_image ignores it. This file is the same for Linux and Windows.
#ifndef PDF_COMBINER_EXIF_ORIENTATION_H_
#define PDF_COMBINER_EXIF_ORIENTATION_H_

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

// Returns the orientation, from 1 to 8, stored in the EXIF data of the JPEG
// that starts at data. 1, which means that no change is needed, is returned
// when there is none.
inline int exif_orientation(const uint8_t* data, size_t size) {
    if (size < 4 || data[0] != 0xFF || data[1] != 0xD8) return 1;

    size_t pos = 2;
    while (pos + 4 <= size && data[pos] == 0xFF) {
        const uint8_t marker = data[pos + 1];
        if (marker == 0xDA) break;  // The image data starts.
        const size_t length = (data[pos + 2] << 8) | data[pos + 3];
        if (length < 2 || pos + 2 + length > size) break;

        if (marker == 0xE1 && length >= 16 && std::memcmp(data + pos + 4, "Exif\0\0", 6) == 0) {
            const uint8_t* tiff = data + pos + 10;
            const size_t tiff_size = length - 8;
            const bool little = tiff[0] == 'I';
            const auto read16 = [&](size_t at) -> uint32_t {
                return little ? tiff[at] | (tiff[at + 1] << 8) : (tiff[at] << 8) | tiff[at + 1];
            };
            const auto read32 = [&](size_t at) -> uint32_t {
                return little ? read16(at) | (read16(at + 2) << 16) : (read16(at) << 16) | read16(at + 2);
            };

            const size_t directory = read32(4);
            if (directory > tiff_size - 2) return 1;
            const uint32_t entries = read16(directory);
            for (uint32_t i = 0; i < entries; ++i) {
                const size_t entry = directory + 2 + i * 12;
                if (entry + 12 > tiff_size) break;
                if (read16(entry) == 0x0112) {
                    const uint32_t orientation = read16(entry + 8);
                    return orientation >= 1 && orientation <= 8 ? static_cast<int>(orientation) : 1;
                }
            }
            return 1;
        }
        pos += 2 + length;
    }
    return 1;
}

// Reads the orientation of an open file, and closes it.
inline int exif_orientation(FILE* file) {
    if (!file) return 1;
    // EXIF data is in the first segments, each one of 64 KiB at most.
    std::vector<uint8_t> header(256 * 1024);
    const size_t size = std::fread(header.data(), 1, header.size(), file);
    std::fclose(file);
    return exif_orientation(header.data(), size);
}

// Rotates and mirrors the pixels as the orientation says. width and height are
// swapped when needed. The result has to be released with free, and is null,
// leaving the given pixels untouched, if there is no memory for it.
inline unsigned char* apply_orientation(const unsigned char* pixels, int* width, int* height, int channels, int orientation) {
    const int w = *width;
    const int h = *height;
    const int new_width = orientation >= 5 ? h : w;
    const int new_height = orientation >= 5 ? w : h;
    unsigned char* result = static_cast<unsigned char*>(std::malloc(static_cast<size_t>(w) * h * channels));
    if (!result) return nullptr;

    for (int y = 0; y < new_height; ++y) {
        for (int x = 0; x < new_width; ++x) {
            int from_x = x;
            int from_y = y;
            switch (orientation) {
                case 2: from_x = w - 1 - x; break;
                case 3: from_x = w - 1 - x; from_y = h - 1 - y; break;
                case 4: from_y = h - 1 - y; break;
                case 5: from_x = y; from_y = x; break;
                case 6: from_x = y; from_y = h - 1 - x; break;
                case 7: from_x = w - 1 - y; from_y = h - 1 - x; break;
                case 8: from_x = w - 1 - y; from_y = x; break;
                default: break;
            }
            std::memcpy(result + (static_cast<size_t>(y) * new_width + x) * channels,
                        pixels + (static_cast<size_t>(from_y) * w + from_x) * channels,
                        channels);
        }
    }
    *width = new_width;
    *height = new_height;
    return result;
}

#endif  // PDF_COMBINER_EXIF_ORIENTATION_H_
