#ifndef PDF_COMBINER_SAVE_BITMAP_TO_PNG_H_
#define PDF_COMBINER_SAVE_BITMAP_TO_PNG_H_

#include "../pdfium/fpdfview.h"
#include <string>

namespace pdf_combiner {
    bool save_bitmap(FPDF_BITMAP bitmap, const std::string& output_path, bool jpeg, int compression);
}

#endif  // PDF_COMBINER_SAVE_BITMAP_TO_PNG_H_
