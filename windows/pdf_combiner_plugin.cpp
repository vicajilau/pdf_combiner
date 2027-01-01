#define _CRT_SECURE_NO_WARNINGS
#include "pdf_combiner_plugin.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <objbase.h>

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <filesystem>
#include <memory>
#include <optional>
#include <sstream>
#include <algorithm>
#include <vector>
#include <iomanip>
#include <fstream>
#include <io.h>
#include <fcntl.h>

#include "include/pdfium/fpdfview.h"
#include "include/pdfium/fpdf_edit.h"
#include "include/pdfium/fpdf_save.h"
#include "include/pdfium/fpdf_ppo.h"

#include "include/pdf_combiner/exif_orientation.h"
#include "include/pdf_combiner/my_file_write.h"
#include "include/pdf_combiner/save_bitmap_to_png.h"

#include "include/pdf_combiner/stb_image.h"
#include "include/pdf_combiner/stb_image_resize2.h"
#include "include/pdf_combiner/stb_image_write.h"

#ifdef HAS_HEIF
#include <libheif/heif.h>
#endif

namespace pdf_combiner {

    namespace {

    // Paths arrive from Dart as UTF-8, while the narrow Windows APIs expect the
    // ANSI code page, which breaks any name with characters outside of it.
    std::wstring ToWide(const std::string& text) {
        const int length = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
        std::wstring wide(length, L'\0');
        MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), wide.data(), length);
        return wide;
    }

    void DeleteTemporalFile(const std::string& path) {
        DeleteFileW(ToWide(path).c_str());
    }

    // Replies on the platform thread to a call processed on another one.
    class PlatformThreadResult : public flutter::MethodResult<flutter::EncodableValue> {
    public:
        PlatformThreadResult(std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
                             BackgroundRunner* runner)
            : result_(std::move(result)), runner_(runner) {}

    protected:
        void SuccessInternal(const flutter::EncodableValue* value) override {
            std::optional<flutter::EncodableValue> copy;
            if (value) copy = *value;
            runner_->RunOnPlatformThread([result = result_, copy] {
                if (copy) {
                    result->Success(*copy);
                } else {
                    result->Success();
                }
            });
        }

        void ErrorInternal(const std::string& code, const std::string& message,
                           const flutter::EncodableValue*) override {
            runner_->RunOnPlatformThread([result = result_, code, message] { result->Error(code, message); });
        }

        void NotImplementedInternal() override {
            runner_->RunOnPlatformThread([result = result_] { result->NotImplemented(); });
        }

    private:
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result_;
        BackgroundRunner* runner_;
    };

    }  // namespace

    int MyWriteBlock(struct FPDF_FILEWRITE_* pThis, const void* pData, unsigned long size) {
        MyFileWrite* pMe = (MyFileWrite*)pThis;
        if (!pMe || !pData) return 0;
        if (!pMe->file) {
            if (_wfopen_s(&pMe->file, ToWide(pMe->filename).c_str(), L"wb") != 0 || !pMe->file) return 0;
        }
        size_t written = fwrite(pData, 1, size, pMe->file);
        return (written == size) ? 1 : 0;
    }

    std::string ProcessHeic(const std::string& path) {
#ifdef HAS_HEIF
        // Suppress stderr during HEIF initialization to hide "LoadLibraryA error: 193"
        // This error usually happens because libheif scans for plugins and finds incompatible (32-bit) DLLs,
        // but it doesn't affect functionality since the built-in decoder works.
        int saved_stderr = _dup(_fileno(stderr));
        int null_fd = _open("NUL", _O_WRONLY);
        if (null_fd != -1) {
            fflush(stderr);
            _dup2(null_fd, _fileno(stderr));
        }

        std::ifstream input(std::filesystem::path(ToWide(path)), std::ios::binary);
        const std::vector<char> content((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>());
        heif_context* ctx = heif_context_alloc();
        heif_error err = heif_context_read_from_memory_without_copy(ctx, content.data(), content.size(), nullptr);
        
        // Restore stderr
        if (null_fd != -1) {
            fflush(stderr);
            _dup2(saved_stderr, _fileno(stderr));
            _close(null_fd);
        }
        _close(saved_stderr);

        if (err.code != heif_error_Ok) { heif_context_free(ctx); return ""; }

        heif_image_handle* handle = nullptr;
        err = heif_context_get_primary_image_handle(ctx, &handle);
        if (err.code != heif_error_Ok) { heif_context_free(ctx); return ""; }

        heif_image* img = nullptr;
        err = heif_decode_image(handle, &img, heif_colorspace_RGB, heif_chroma_interleaved_RGB, nullptr);
        if (err.code != heif_error_Ok) {
            heif_image_handle_release(handle);
            heif_context_free(ctx);
            return "";
        }

        int width = heif_image_get_width(img, heif_channel_interleaved);
        int height = heif_image_get_height(img, heif_channel_interleaved);
        int stride;
        const uint8_t* data = heif_image_get_plane_readonly(img, heif_channel_interleaved, &stride);

        std::string out_jpg = path + ".tmp.jpg";
        int success = stbi_write_jpg(out_jpg.c_str(), width, height, 3, data, 85);

        heif_image_release(img);
        heif_image_handle_release(handle);
        heif_context_free(ctx);
        return success ? out_jpg : "";
#else
        return "";
#endif
    }

    void PdfCombinerPlugin::RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar) {
        auto channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
                registrar->messenger(), "pdf_combiner", &flutter::StandardMethodCodec::GetInstance());
        auto plugin = std::make_unique<PdfCombinerPlugin>();
        channel->SetMethodCallHandler([plugin_pointer = plugin.get()](const auto &call, auto result) {
            plugin_pointer->HandleMethodCall(call, std::move(result));
        });
        registrar->AddPlugin(std::move(plugin));
    }

    PdfCombinerPlugin::PdfCombinerPlugin() {
        // Prevent libheif from loading incompatible plugins from system path
        // by pointing the plugin path to a non-existent directory.
        // We use both SetEnvironmentVariableA (Windows API) and _putenv (C runtime)
        // to ensure the library sees the change regardless of how it checks env vars.
        SetEnvironmentVariableA("LIBHEIF_PLUGIN_PATH", "HeifPlugins_Disabled");
        SetEnvironmentVariableW(L"LIBHEIF_PLUGIN_PATH", L"HeifPlugins_Disabled");
        _putenv("LIBHEIF_PLUGIN_PATH=HeifPlugins_Disabled");
        
        FPDF_InitLibrary(); 
        runner_ = std::make_unique<BackgroundRunner>();
    }
    PdfCombinerPlugin::~PdfCombinerPlugin() {
        // Waits for the running operation, which uses the library.
        runner_.reset();
        FPDF_DestroyLibrary();
    }

    void PdfCombinerPlugin::HandleMethodCall(const flutter::MethodCall<flutter::EncodableValue> &method_call,
                                             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        const flutter::EncodableValue* dart_arguments = method_call.arguments();
        auto args = std::get_if<flutter::EncodableMap>(dart_arguments);
        if (!args) {
            result->Error("INVALID_ARGUMENTS", "Expected a map of arguments.");
            return;
        }
        const std::string method = method_call.method_name();
        if (method != "mergeMultiplePDF" && method != "createPDFFromMultipleImage" &&
            method != "createImagesFromPDF") {
            result->NotImplemented();
            return;
        }

        // Processing documents takes long, and would freeze the window.
        std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared = std::move(result);
        runner_->Run([this, method, arguments = *args, shared] {
            auto reply = std::make_unique<PlatformThreadResult>(shared, runner_.get());
            try {
                if (method == "mergeMultiplePDF") {
                    merge_multiple_pdfs(arguments, std::move(reply));
                } else if (method == "createPDFFromMultipleImage") {
                    create_pdf_from_multiple_image(arguments, std::move(reply));
                } else {
                    create_images_from_pdf(arguments, std::move(reply));
                }
            } catch (const std::exception& e) {
                PlatformThreadResult(shared, runner_.get()).Error("unexpected_error", e.what());
            }
        });
    }

    void PdfCombinerPlugin::merge_multiple_pdfs(const flutter::EncodableMap& args,
                                                std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        auto paths_it = args.find(flutter::EncodableValue("paths"));
        auto output_it = args.find(flutter::EncodableValue("outputDirPath"));
        std::vector<std::string> input_paths;
        if (paths_it != args.end() && std::holds_alternative<std::vector<flutter::EncodableValue>>(paths_it->second)) {
            for (const auto& path_value : std::get<std::vector<flutter::EncodableValue>>(paths_it->second)) {
                if (std::holds_alternative<std::string>(path_value)) input_paths.push_back(std::get<std::string>(path_value));
            }
        }
        std::string output_path = std::get<std::string>(output_it->second);
        FPDF_DOCUMENT new_doc = FPDF_CreateNewDocument();
        int total_pages = 0;
        for (const auto& input_path : input_paths) {
            FPDF_DOCUMENT doc = FPDF_LoadDocument(input_path.c_str(), nullptr);
            if (!doc) {
                FPDF_CloseDocument(new_doc);
                result->Error("document_loading_failed", "Failed to load document: " + input_path);
                return;
            }
            int page_count = FPDF_GetPageCount(doc);
            if (!FPDF_ImportPages(new_doc, doc, nullptr, total_pages)) {
                FPDF_CloseDocument(doc);
                FPDF_CloseDocument(new_doc);
                result->Error("page_import_failed", "Failed to import the pages of: " + input_path);
                return;
            }
            total_pages += page_count;
            FPDF_CloseDocument(doc);
        }
        MyFileWrite file_write;
        file_write.version = 1;
        file_write.WriteBlock = MyWriteBlock;
        file_write.filename = output_path.c_str();
        file_write.file = nullptr;
        const bool saved = FPDF_SaveAsCopy(new_doc, (FPDF_FILEWRITE*)&file_write, FPDF_NO_INCREMENTAL);
        if (file_write.file) fclose(file_write.file);
        FPDF_CloseDocument(new_doc);
        if (!saved) {
            result->Error("document_save_failed", "Failed to save: " + output_path);
            return;
        }
        result->Success(flutter::EncodableValue(output_path));
    }

    void PdfCombinerPlugin::create_pdf_from_multiple_image(const flutter::EncodableMap& args,
                                                           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        auto paths_it = args.find(flutter::EncodableValue("paths"));
        auto output_it = args.find(flutter::EncodableValue("outputDirPath"));
        auto width_it = args.find(flutter::EncodableValue("width"));
        auto height_it = args.find(flutter::EncodableValue("height"));
        auto keep_aspect_ratio_it = args.find(flutter::EncodableValue("keepAspectRatio"));
        
        std::vector<std::string> input_paths;
        const auto& path_list = std::get<std::vector<flutter::EncodableValue>>(paths_it->second);
        for (const auto& path_value : path_list) input_paths.push_back(std::get<std::string>(path_value));
        
        std::string output_path = std::get<std::string>(output_it->second);
        int max_width = std::get<int>(width_it->second);
        int max_height = std::get<int>(height_it->second);
        bool keep_aspect_ratio = std::get<bool>(keep_aspect_ratio_it->second);
        
        FPDF_DOCUMENT new_doc = FPDF_CreateNewDocument();

        for (const auto& path : input_paths) {
            std::string current_path = path;
            bool is_temp = false;

            // An image that cannot be added fails the whole document instead of
            // being left out of it.
            const auto fail = [&](const std::string& reason) {
                if (is_temp) DeleteTemporalFile(current_path);
                FPDF_CloseDocument(new_doc);
                result->Error("image_loading_failed", reason + ": " + path);
            };

            bool is_heic = (path.find(".heic") != std::string::npos || path.find(".HEIC") != std::string::npos ||
                           path.find(".heif") != std::string::npos || path.find(".HEIF") != std::string::npos);

            if (is_heic) {
                current_path = ProcessHeic(path);
                if (current_path.empty()) {
                    fail("Failed to load HEIC image, which requires libheif");
                    return;
                }
                is_temp = true;
            }

            // The content tells the format: the extension may be missing or wrong.
            bool is_jpg = false;
            {
                std::ifstream header(std::filesystem::path(ToWide(current_path)), std::ios::binary);
                is_jpg = header.get() == 0xFF && header.get() == 0xD8;
            }

            // Phones store photos sideways and say how to turn them in the EXIF data.
            const int orientation = exif_orientation(_wfopen(ToWide(current_path).c_str(), L"rb"));

            int w = 0, h = 0, c = 0;
            if (max_width != 0 || max_height != 0 || !is_jpg || orientation != 1) {
                unsigned char* pixels = stbi_load(current_path.c_str(), &w, &h, &c, 3);
                if (!pixels) {
                    fail("Failed to load image");
                    return;
                }
                if (orientation != 1) {
                    unsigned char* upright = apply_orientation(pixels, &w, &h, 3, orientation);
                    stbi_image_free(pixels);
                    if (!upright) {
                        fail("Failed to rotate image");
                        return;
                    }
                    pixels = upright;
                }
                int new_width = w;
                int new_height = h;
                if (max_width != 0 || max_height != 0) {
                    // A side set to 0 follows the aspect ratio of the image, and
                    // so does the height when the aspect ratio has to be kept.
                    const double ratio = static_cast<double>(h) / w;
                    new_width = max_width != 0 ? max_width : (std::max)(1, static_cast<int>(max_height / ratio));
                    new_height = max_height != 0 && (max_width == 0 || !keep_aspect_ratio)
                                     ? max_height
                                     : (std::max)(1, static_cast<int>(new_width * ratio));
                }

                std::vector<unsigned char> resized;
                const unsigned char* output = pixels;
                if (new_width != w || new_height != h) {
                    resized.resize(static_cast<size_t>(new_width) * new_height * 3);
                    if (!stbir_resize_uint8_linear(pixels, w, h, 0, resized.data(), new_width, new_height, 0, STBIR_RGB)) {
                        stbi_image_free(pixels);
                        fail("Failed to resize image");
                        return;
                    }
                    output = resized.data();
                }

                const std::string converted_path = path + ".conv.jpg";
                const bool written = stbi_write_jpg(converted_path.c_str(), new_width, new_height, 3, output, 80) != 0;
                stbi_image_free(pixels);
                if (!written) {
                    fail("Failed to convert image");
                    return;
                }
                if (is_temp) DeleteTemporalFile(current_path);
                current_path = converted_path;
                is_temp = true;
                w = new_width;
                h = new_height;
            } else if (!stbi_info(current_path.c_str(), &w, &h, &c)) {
                fail("Failed to load image");
                return;
            }

            std::ifstream file(std::filesystem::path(ToWide(current_path)), std::ios::binary | std::ios::ate);
            if (!file.is_open()) {
                fail("Failed to read image");
                return;
            }
            const std::streamsize size = file.tellg();
            file.seekg(0, std::ios::beg);
            std::vector<char> buffer(size);
            if (!file.read(buffer.data(), size)) {
                fail("Failed to read image");
                return;
            }
            file.close();

            FPDF_FILEACCESS access;
            access.m_FileLen = (unsigned long)size;
            access.m_Param = buffer.data();
            access.m_GetBlock = [](void* param, unsigned long pos, unsigned char* buf, unsigned long sz) -> int {
                memcpy(buf, (char*)param + pos, sz);
                return 1;
            };

            FPDF_PAGE new_page = FPDFPage_New(new_doc, FPDF_GetPageCount(new_doc), (double)w, (double)h);
            FPDF_PAGEOBJECT image_obj = FPDFPageObj_NewImageObj(new_doc);
            if (!FPDFImageObj_LoadJpegFileInline(nullptr, 0, image_obj, &access)) {
                FPDFPageObj_Destroy(image_obj);
                FPDF_ClosePage(new_page);
                fail("Failed to add image");
                return;
            }
            FPDFPageObj_Transform(image_obj, (double)w, 0, 0, (double)h, 0, 0);
            FPDFPage_InsertObject(new_page, image_obj);
            FPDFPage_GenerateContent(new_page);
            FPDF_ClosePage(new_page);

            if (is_temp) DeleteTemporalFile(current_path);
        }

        MyFileWrite fw;
        fw.version = 1; fw.WriteBlock = MyWriteBlock; fw.filename = output_path.c_str(); fw.file = nullptr;
        const bool saved = FPDF_SaveAsCopy(new_doc, (FPDF_FILEWRITE*)&fw, FPDF_NO_INCREMENTAL);
        if (fw.file) fclose(fw.file);
        FPDF_CloseDocument(new_doc);
        if (!saved) {
            result->Error("document_save_failed", "Failed to save: " + output_path);
            return;
        }
        result->Success(flutter::EncodableValue(output_path));
    }

    void PdfCombinerPlugin::create_images_from_pdf(const flutter::EncodableMap& args,
                                                  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        std::string input_path = std::get<std::string>(args.at(flutter::EncodableValue("path")));
        std::string output_path = std::get<std::string>(args.at(flutter::EncodableValue("outputDirPath")));
        int max_width = std::get<int>(args.at(flutter::EncodableValue("width")));
        int max_height = std::get<int>(args.at(flutter::EncodableValue("height")));
        int quality = std::get<int>(args.at(flutter::EncodableValue("quality")));
        const bool jpeg = std::get<std::string>(args.at(flutter::EncodableValue("format"))) == "jpg";
        const std::string extension = jpeg ? ".jpg" : ".png";
        bool create_one_image = std::get<bool>(args.at(flutter::EncodableValue("createOneImage")));
        
        FPDF_DOCUMENT doc = FPDF_LoadDocument(input_path.c_str(), nullptr);
        if (!doc) {
            result->Error("PDF_ERROR", "Could not load PDF document");
            return;
        }
        
        int page_count = FPDF_GetPageCount(doc);
        auto max_pages_entry = args.find(flutter::EncodableValue("maxPages"));
        if (max_pages_entry != args.end()) {
            if (const int* max_pages = std::get_if<int>(&max_pages_entry->second)) {
                page_count = (std::min)(page_count, *max_pages);
            }
        }
        std::vector<flutter::EncodableValue> image_paths;
        
        if (create_one_image) {
            int total_width = 0, total_height = 0;
            std::vector<FPDF_PAGE> pages(page_count);
            std::vector<double> p_widths(page_count), p_heights(page_count);
            for (int i = 0; i < page_count; ++i) {
                pages[i] = FPDF_LoadPage(doc, i);
                const double page_width = FPDF_GetPageWidth(pages[i]);
                const double page_height = FPDF_GetPageHeight(pages[i]);
                double w = page_width;
                double h = page_height;
                // A side set to 0 follows the aspect ratio of the page.
                if (max_width != 0 || max_height != 0) {
                    w = max_width != 0 ? (double)max_width : (std::max)(1.0, max_height * page_width / page_height);
                    h = max_height != 0 ? (double)max_height : (std::max)(1.0, max_width * page_height / page_width);
                }
                p_widths[i] = w; p_heights[i] = h;
                total_width = (total_width > (int)w) ? total_width : (int)w;
                total_height += (int)h;
            }
            FPDF_BITMAP combined = FPDFBitmap_Create(total_width, total_height, 1);
            FPDFBitmap_FillRect(combined, 0, 0, total_width, total_height, 0xFFFFFFFF);
            
            int current_y = 0;
            for (int i = 0; i < page_count; ++i) {
                FPDF_RenderPageBitmap(combined, pages[i], 0, current_y, (int)p_widths[i], (int)p_heights[i], 0, FPDF_ANNOT);
                current_y += (int)p_heights[i];
                FPDF_ClosePage(pages[i]);
            }
            std::string out_img = output_path + "/image" + extension;
            const bool saved = save_bitmap(combined, out_img, jpeg, quality);
            FPDFBitmap_Destroy(combined);
            if (!saved) {
                FPDF_CloseDocument(doc);
                result->Error("image_save_failed", "Failed to save: " + out_img);
                return;
            }
            image_paths.push_back(flutter::EncodableValue(out_img));
        } else {
            for (int i = 0; i < page_count; ++i) {
                FPDF_PAGE page = FPDF_LoadPage(doc, i);
                const double page_width = FPDF_GetPageWidth(page);
                const double page_height = FPDF_GetPageHeight(page);
                int w = (int)page_width;
                int h = (int)page_height;
                // A side set to 0 follows the aspect ratio of the page.
                if (max_width != 0 || max_height != 0) {
                    w = max_width != 0 ? max_width : (std::max)(1, (int)(max_height * page_width / page_height));
                    h = max_height != 0 ? max_height : (std::max)(1, (int)(max_width * page_height / page_width));
                }
                FPDF_BITMAP bitmap = FPDFBitmap_Create(w, h, 1);
                FPDFBitmap_FillRect(bitmap, 0, 0, w, h, 0xFFFFFFFF);
                FPDF_RenderPageBitmap(bitmap, page, 0, 0, w, h, 0, FPDF_ANNOT);
                std::string out_img = output_path + "/image_" + std::to_string(i+1) + extension;
                const bool saved = save_bitmap(bitmap, out_img, jpeg, quality);
                FPDFBitmap_Destroy(bitmap);
                FPDF_ClosePage(page);
                if (!saved) {
                    FPDF_CloseDocument(doc);
                    result->Error("image_save_failed", "Failed to save: " + out_img);
                    return;
                }
                image_paths.push_back(flutter::EncodableValue(out_img));
            }
        }
        FPDF_CloseDocument(doc);
        result->Success(flutter::EncodableValue(image_paths));
    }
}
