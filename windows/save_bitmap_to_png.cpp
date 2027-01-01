#include "include/pdf_combiner/save_bitmap_to_png.h"
#include <vector>
#include "include/pdf_combiner/stb_image_write.h"

namespace pdf_combiner {

bool save_bitmap(FPDF_BITMAP bitmap, const std::string& output_path, bool jpeg, int compression) {
    int width = FPDFBitmap_GetWidth(bitmap);
    int height = FPDFBitmap_GetHeight(bitmap);
    void* buffer = FPDFBitmap_GetBuffer(bitmap);

    if (!buffer) {
        return false;
    }

    std::vector<uint8_t> rgba_buffer(width * height * 4);
    uint8_t* src = static_cast<uint8_t*>(buffer);
    uint8_t* dst = rgba_buffer.data();

    for (int i = 0; i < width * height; i++) {
        dst[0] = src[2];
        dst[1] = src[1];
        dst[2] = src[0];
        dst[3] = src[3];
        src += 4;
        dst += 4;
    }

    if (jpeg) {
        // stb treats a quality of 0 as its default.
        const int quality = compression < 100 ? 100 - compression : 1;
        return stbi_write_jpg(output_path.c_str(), width, height, 4, rgba_buffer.data(), quality) != 0;
    }

    return stbi_write_png(output_path.c_str(), width, height, 4, rgba_buffer.data(), width * 4) != 0;
}

} // namespace pdf_combiner
