// Paths arrive from Dart as UTF-8.
#define STBI_WINDOWS_UTF8
#define STBIW_WINDOWS_UTF8

#define STB_IMAGE_IMPLEMENTATION
#include "include/pdf_combiner/stb_image.h"

#define STB_IMAGE_RESIZE_IMPLEMENTATION
#include "include/pdf_combiner/stb_image_resize2.h"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "include/pdf_combiner/stb_image_write.h"
