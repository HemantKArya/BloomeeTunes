#ifndef FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLATFORM_DISPATCHER_H_
#define FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLATFORM_DISPATCHER_H_

#include <windows.h>

#include <deque>
#include <functional>
#include <memory>
#include <mutex>

namespace audio_service_win {

// Runs tasks on the platform (UI) thread.
//
// SMTC events and async WinRT completions arrive on thread-pool threads, but
// Flutter channels and the SMTC objects owned by this plugin are only touched
// on the platform thread. Any thread may Post(); tasks run later, in order, on
// the thread that called Create(), from its normal message loop.
//
// Backed by a private message-only window, so it does not depend on the app's
// window (works for any engine/view setup and never interferes with the
// window's own message handling).
//
// Posting never blocks on the platform thread, so it can never deadlock it.
class PlatformDispatcher {
 public:
  // Must be called on the platform thread. Returns nullptr on failure.
  static std::shared_ptr<PlatformDispatcher> Create();

  ~PlatformDispatcher();

  PlatformDispatcher(const PlatformDispatcher&) = delete;
  PlatformDispatcher& operator=(const PlatformDispatcher&) = delete;

  // Thread-safe. Returns false (and drops the task) after Shutdown().
  bool Post(std::function<void()> task);

  // Platform thread only. Drops pending tasks; later Post() calls are no-ops.
  void Shutdown();

 private:
  PlatformDispatcher() = default;

  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  void Drain();

  std::mutex mutex_;
  std::deque<std::function<void()>> tasks_;
  HWND hwnd_ = nullptr;
  // A wake-up message is already queued; avoids flooding the message queue.
  bool wake_pending_ = false;
};

}  // namespace audio_service_win

#endif  // FLUTTER_PLUGIN_AUDIO_SERVICE_WIN_PLATFORM_DISPATCHER_H_
