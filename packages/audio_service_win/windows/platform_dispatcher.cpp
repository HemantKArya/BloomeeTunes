#include "platform_dispatcher.h"

#include <iostream>
#include <utility>

// Handle of the module (this plugin DLL) the code is linked into.
extern "C" IMAGE_DOS_HEADER __ImageBase;

namespace audio_service_win {

namespace {

constexpr wchar_t kWindowClassName[] = L"AudioServiceWinDispatcherWindow";
constexpr UINT kWakeMessage = WM_APP + 0x4A53;

HINSTANCE ModuleHandle() { return reinterpret_cast<HINSTANCE>(&__ImageBase); }

}  // namespace

std::shared_ptr<PlatformDispatcher> PlatformDispatcher::Create() {
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = &PlatformDispatcher::WndProc;
  wc.hInstance = ModuleHandle();
  wc.lpszClassName = kWindowClassName;
  if (!::RegisterClassExW(&wc) &&
      ::GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
    std::cerr << "audio_service_win: RegisterClassEx failed: "
              << ::GetLastError() << std::endl;
    return nullptr;
  }

  std::shared_ptr<PlatformDispatcher> dispatcher(new PlatformDispatcher());
  HWND hwnd = ::CreateWindowExW(0, kWindowClassName, L"", 0, 0, 0, 0, 0,
                                HWND_MESSAGE, nullptr, ModuleHandle(), nullptr);
  if (hwnd == nullptr) {
    std::cerr << "audio_service_win: CreateWindowEx failed: "
              << ::GetLastError() << std::endl;
    return nullptr;
  }
  ::SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(dispatcher.get()));
  dispatcher->hwnd_ = hwnd;
  return dispatcher;
}

PlatformDispatcher::~PlatformDispatcher() { Shutdown(); }

bool PlatformDispatcher::Post(std::function<void()> task) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (hwnd_ == nullptr) return false;
  tasks_.push_back(std::move(task));
  if (!wake_pending_) {
    // Non-blocking. If it fails (message queue full), the next Post retries
    // and the queued task is kept.
    wake_pending_ = ::PostMessageW(hwnd_, kWakeMessage, 0, 0) != FALSE;
  }
  return true;
}

void PlatformDispatcher::Shutdown() {
  HWND hwnd;
  std::deque<std::function<void()>> dropped;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    hwnd = hwnd_;
    hwnd_ = nullptr;
    dropped.swap(tasks_);
  }
  // `dropped` is destroyed outside the lock (tasks may own resources).
  if (hwnd != nullptr) {
    ::SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
    ::DestroyWindow(hwnd);
  }
}

void PlatformDispatcher::Drain() {
  std::deque<std::function<void()>> local;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    local.swap(tasks_);
    wake_pending_ = false;
  }
  for (auto& task : local) {
    try {
      task();
    } catch (...) {
      // A task must never take down the message loop.
      std::cerr << "audio_service_win: dispatched task threw" << std::endl;
    }
  }
}

// static
LRESULT CALLBACK PlatformDispatcher::WndProc(HWND hwnd, UINT message,
                                             WPARAM wparam, LPARAM lparam) {
  if (message == kWakeMessage) {
    auto* self = reinterpret_cast<PlatformDispatcher*>(
        ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (self != nullptr) self->Drain();
    return 0;
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}

}  // namespace audio_service_win
