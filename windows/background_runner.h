#ifndef FLUTTER_PLUGIN_PDF_COMBINER_BACKGROUND_RUNNER_H_
#define FLUTTER_PLUGIN_PDF_COMBINER_BACKGROUND_RUNNER_H_

#include <windows.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>

namespace pdf_combiner {

// Runs tasks one after another on a worker thread, and brings their replies back
// to the thread that created it, as Flutter channels require. It has to be
// created and destroyed on the platform thread.
class BackgroundRunner {
 public:
  BackgroundRunner();
  ~BackgroundRunner();

  BackgroundRunner(const BackgroundRunner&) = delete;
  BackgroundRunner& operator=(const BackgroundRunner&) = delete;

  // Queues a task for the worker thread.
  void Run(std::function<void()> task);

  // Queues a task for the platform thread.
  void RunOnPlatformThread(std::function<void()> task);

 private:
  void Work();

  HWND window_ = nullptr;
  std::mutex mutex_;
  std::condition_variable pending_;
  std::deque<std::function<void()>> tasks_;
  bool stopping_ = false;
  std::thread worker_;
};

}  // namespace pdf_combiner

#endif  // FLUTTER_PLUGIN_PDF_COMBINER_BACKGROUND_RUNNER_H_
