#include "background_runner.h"

#include <memory>
#include <utility>

namespace pdf_combiner {

namespace {

constexpr wchar_t kWindowClass[] = L"PdfCombinerBackgroundRunner";
constexpr UINT kRunTask = WM_APP + 1;

// PDFium is not thread safe, and there is a runner for each Flutter engine.
std::mutex pdfium_mutex;

LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kRunTask) {
    std::unique_ptr<std::function<void()>> task(
        reinterpret_cast<std::function<void()>*>(lparam));
    (*task)();
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

}  // namespace

BackgroundRunner::BackgroundRunner() {
  WNDCLASSW window_class = {};
  window_class.lpfnWndProc = WindowProc;
  window_class.hInstance = GetModuleHandleW(nullptr);
  window_class.lpszClassName = kWindowClass;
  // Fails harmlessly if another engine has already registered it.
  RegisterClassW(&window_class);
  window_ = CreateWindowExW(0, kWindowClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE,
                            nullptr, window_class.hInstance, nullptr);
  worker_ = std::thread([this] { Work(); });
}

BackgroundRunner::~BackgroundRunner() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
  }
  pending_.notify_one();
  worker_.join();
  DestroyWindow(window_);
}

void BackgroundRunner::Run(std::function<void()> task) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    tasks_.push_back(std::move(task));
  }
  pending_.notify_one();
}

void BackgroundRunner::RunOnPlatformThread(std::function<void()> task) {
  auto* message = new std::function<void()>(std::move(task));
  if (!PostMessageW(window_, kRunTask, 0, reinterpret_cast<LPARAM>(message))) {
    delete message;
  }
}

void BackgroundRunner::Work() {
  while (true) {
    std::function<void()> task;
    {
      std::unique_lock<std::mutex> lock(mutex_);
      pending_.wait(lock, [this] { return stopping_ || !tasks_.empty(); });
      if (stopping_) return;
      task = std::move(tasks_.front());
      tasks_.pop_front();
    }
    std::lock_guard<std::mutex> lock(pdfium_mutex);
    task();
  }
}

}  // namespace pdf_combiner
