#include "startup_internal.h"

#include <shellapi.h>

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <utility>

namespace nimvello_desktop {
namespace {

using Arguments = std::vector<std::wstring>;

constexpr wchar_t kReceiverClass[] = L"NimvelloDesktopReceiver";
constexpr wchar_t kBridgeClass[] = L"NimvelloDesktopBridge";
constexpr wchar_t kStartupClass[] = L"NimvelloDesktopStartup";

// Identifies our WM_COPYDATA messages. Any process of the same user can send
// one, so the content is checked and treated as untrusted arguments.
constexpr ULONG_PTR kLaunchMessage = 0x4E564C31;

// Windows limits a command line to 32767 characters.
constexpr DWORD kMaxPayloadBytes = 32768 * sizeof(wchar_t);

constexpr DWORD kForwardTimeoutMs = 10000;
constexpr DWORD kForwardPollMs = 25;
constexpr DWORD kThreadReadyTimeoutMs = 10000;
constexpr UINT kDefaultDelayMs = 50;
constexpr UINT kDefaultSlowMs = 20000;

// Messages to the receiver window, on the startup thread.
constexpr UINT kSetText = WM_APP + 1;
constexpr UINT kShowFailure = WM_APP + 2;
constexpr UINT kCloseStartupWindow = WM_APP + 3;
constexpr UINT kStopReceiving = WM_APP + 4;
constexpr UINT kHideStartupWindow = WM_APP + 5;

// Messages to the bridge window, on the main thread.
constexpr UINT kDeliverLaunches = WM_APP + 1;

constexpr UINT_PTR kDelayTimer = 1;
constexpr UINT_PTR kSlowTimer = 2;

// Tells the process that Retry starts that a user is waiting for it, even if the
// first launch was by the system at login.
constexpr wchar_t kRetryVariable[] = L"NIMVELLO_DESKTOP_RETRY";

constexpr int kRetryButton = 101;
constexpr int kExitButton = 102;

const wchar_t* const kDefaultTexts[kNimvelloTextCount] = {
    L"Starting\u2026",
    L"Loading your data\u2026",
    L"Restoring your session\u2026",
    L"Almost ready\u2026",
    L"This is taking longer than usual. You can wait or try again.",
    L"The app could not start.",
    L"Try again",
    L"Exit",
};

class ScopedLock {
 public:
  explicit ScopedLock(SRWLOCK* lock) : lock_(lock) {
    ::AcquireSRWLockExclusive(lock_);
  }
  ~ScopedLock() { ::ReleaseSRWLockExclusive(lock_); }
  ScopedLock(const ScopedLock&) = delete;
  ScopedLock& operator=(const ScopedLock&) = delete;

 private:
  SRWLOCK* lock_;
};

struct State {
  // Written by NimvelloStartupBegin before the startup thread exists, and only
  // read afterwards.
  std::wstring app_id;
  std::wstring app_name;
  std::wstring instance_name;
  std::wstring texts[kNimvelloTextCount];
  int icon_resource = 0;
  bool startup_window_enabled = true;
  UINT delay_ms = kDefaultDelayMs;
  UINT slow_ms = kDefaultSlowMs;
  std::wstring auto_start_argument;
  bool auto_start = false;

  // Held until the process ends, so that Windows releases it.
  HANDLE instance_mutex = nullptr;
  HANDLE thread = nullptr;
  HANDLE thread_ready = nullptr;
  HWND receiver = nullptr;

  // Main thread only.
  HWND bridge = nullptr;
  HWND main_window = nullptr;
  LaunchHandler handler;
  const void* handler_owner = nullptr;
  bool first_frame = false;

  // Shared between the two threads.
  SRWLOCK lock = SRWLOCK_INIT;
  std::deque<Arguments> launches;
  bool launched_again = false;
  bool start_hidden = false;
};

State* g_state = nullptr;

// The startup window. It lives on its own thread, so it can be drawn and
// clicked while the main thread is busy creating the engine.
struct StartupWindow {
  HWND window = nullptr;
  HWND status = nullptr;
  HWND retry = nullptr;
  HWND exit = nullptr;
  HFONT font = nullptr;
  bool closed = false;
  bool offers_exit = false;
};

StartupWindow g_window;

// Whether this launch shows no window. A launch by the user in the meantime
// ends that.
bool StaysHidden() {
  ScopedLock lock(&g_state->lock);
  return (g_state->auto_start || g_state->start_hidden) &&
         !g_state->launched_again;
}

bool IsAutoStart(const Arguments& arguments) {
  return std::find(arguments.begin(), arguments.end(),
                   g_state->auto_start_argument) != arguments.end();
}

Arguments CurrentArguments() {
  Arguments arguments;
  int count = 0;
  wchar_t** values = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  if (values == nullptr) return arguments;
  // The first value is the program name.
  for (int i = 1; i < count; i++) arguments.emplace_back(values[i]);
  ::LocalFree(values);
  return arguments;
}

// Each argument is followed by a null character, which an argument can't
// contain.
std::vector<wchar_t> Encode(const Arguments& arguments) {
  std::vector<wchar_t> payload;
  for (const std::wstring& argument : arguments) {
    payload.insert(payload.end(), argument.begin(), argument.end());
    payload.push_back(L'\0');
  }
  return payload;
}

bool Decode(const COPYDATASTRUCT* data, Arguments* arguments) {
  if (data == nullptr || data->dwData != kLaunchMessage) return false;
  if (data->cbData == 0) return true;
  if (data->lpData == nullptr || data->cbData > kMaxPayloadBytes ||
      data->cbData % sizeof(wchar_t) != 0) {
    return false;
  }
  std::vector<wchar_t> payload(data->cbData / sizeof(wchar_t));
  std::memcpy(payload.data(), data->lpData, data->cbData);
  if (payload.back() != L'\0') return false;
  auto start = payload.begin();
  while (start != payload.end()) {
    const auto end = std::find(start, payload.end(), L'\0');
    arguments->emplace_back(start, end);
    start = end + 1;
  }
  return true;
}

// Kernel object names can't contain a backslash and have a limited length.
std::wstring InstanceName(const std::wstring& app_id) {
  std::wstring name = app_id.substr(0, 180);
  std::replace(name.begin(), name.end(), L'\\', L'_');
  return L"nimvello_desktop." + name;
}

bool ForwardTo(HWND receiver) {
  DWORD process = 0;
  ::GetWindowThreadProcessId(receiver, &process);
  // The user launched this process, so it may let the other one come forward.
  ::AllowSetForegroundWindow(process);

  std::vector<wchar_t> payload = Encode(CurrentArguments());
  COPYDATASTRUCT data{};
  data.dwData = kLaunchMessage;
  data.cbData = static_cast<DWORD>(payload.size() * sizeof(wchar_t));
  data.lpData = payload.empty() ? nullptr : payload.data();
  DWORD_PTR accepted = 0;
  const LRESULT sent = ::SendMessageTimeoutW(
      receiver, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data),
      SMTO_ABORTIFHUNG, kForwardTimeoutMs, &accepted);
  return sent != 0 && accepted == TRUE;
}

// Returns primary once this process holds |mutex|. While another process holds
// it, looks for that process's receiver and forwards to it once. The other
// process may not have created its receiver yet, or may be about to exit, so
// both are tried until the time is up.
NimvelloStartupResult Arbitrate(HANDLE mutex, const std::wstring& name) {
  const ULONGLONG deadline = ::GetTickCount64() + kForwardTimeoutMs;
  DWORD wait = 0;
  while (true) {
    const DWORD owned = ::WaitForSingleObject(mutex, wait);
    if (owned == WAIT_OBJECT_0 || owned == WAIT_ABANDONED) {
      return kNimvelloStartupPrimary;
    }
    if (owned == WAIT_FAILED) return kNimvelloStartupForwardFailed;
    const HWND receiver =
        ::FindWindowExW(HWND_MESSAGE, nullptr, kReceiverClass, name.c_str());
    if (receiver != nullptr) {
      return ForwardTo(receiver) ? kNimvelloStartupForwarded
                                 : kNimvelloStartupForwardFailed;
    }
    if (::GetTickCount64() >= deadline) return kNimvelloStartupForwardFailed;
    wait = kForwardPollMs;
  }
}

int Scaled(int value, UINT dpi) {
  return ::MulDiv(value, static_cast<int>(dpi), USER_DEFAULT_SCREEN_DPI);
}

HWND CreateChild(const wchar_t* type, const std::wstring& text, DWORD style,
                 RECT bounds, int id) {
  const HWND child = ::CreateWindowExW(
      0, type, text.c_str(), WS_CHILD | style, bounds.left, bounds.top,
      bounds.right - bounds.left, bounds.bottom - bounds.top, g_window.window,
      reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
      ::GetModuleHandleW(nullptr), nullptr);
  if (child != nullptr && g_window.font != nullptr) {
    ::SendMessageW(child, WM_SETFONT, reinterpret_cast<WPARAM>(g_window.font),
                   TRUE);
  }
  return child;
}

void CreateStartupWindow() {
  if (g_window.window != nullptr) return;
  POINT cursor{};
  ::GetCursorPos(&cursor);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  ::GetMonitorInfoW(::MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY),
                    &monitor);

  const UINT dpi = ::GetDpiForSystem();
  const int width = Scaled(380, dpi);
  const int height = Scaled(150, dpi);
  const RECT area = monitor.rcWork;
  // Not a caption or a close button: closing would only hide what the user
  // needs to know.
  //
  // WS_EX_APPWINDOW gives it a taskbar button. WS_EX_TOOLWINDOW keeps libraries
  // from taking it for the app's window. nativeapi looks for that window to find
  // the thread whose window events it reports, and would settle on this thread.
  g_window.window = ::CreateWindowExW(
      WS_EX_APPWINDOW | WS_EX_TOOLWINDOW, kStartupClass, g_state->app_name.c_str(),
      WS_POPUP | WS_DLGFRAME, area.left + (area.right - area.left - width) / 2,
      area.top + (area.bottom - area.top - height) / 2, width, height, nullptr,
      nullptr, ::GetModuleHandleW(nullptr), nullptr);
  if (g_window.window == nullptr) return;

  NONCLIENTMETRICSW metrics{};
  metrics.cbSize = sizeof(metrics);
  if (::SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(metrics),
                              &metrics, 0)) {
    g_window.font = ::CreateFontIndirectW(&metrics.lfMessageFont);
  }

  const int margin = Scaled(20, dpi);
  const int icon_size = Scaled(32, dpi);
  int text_left = margin;
  if (g_state->icon_resource != 0) {
    const HICON icon = static_cast<HICON>(::LoadImageW(
        ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(g_state->icon_resource),
        IMAGE_ICON, icon_size, icon_size, LR_SHARED));
    if (icon != nullptr) {
      ::SendMessageW(g_window.window, WM_SETICON, ICON_BIG,
                     reinterpret_cast<LPARAM>(icon));
      const HWND image =
          CreateChild(L"STATIC", L"", WS_VISIBLE | SS_ICON,
                      {margin, margin, margin + icon_size, margin + icon_size},
                      0);
      ::SendMessageW(image, STM_SETICON, reinterpret_cast<WPARAM>(icon), 0);
      text_left += icon_size + Scaled(14, dpi);
    }
  }
  const int text_right = width - margin;
  const DWORD label = WS_VISIBLE | SS_LEFT | SS_NOPREFIX;
  CreateChild(L"STATIC", g_state->app_name, label,
              {text_left, margin, text_right, margin + Scaled(20, dpi)}, 0);
  g_window.status = CreateChild(
      L"STATIC", g_state->texts[kNimvelloTextStarting], label,
      {text_left, margin + Scaled(22, dpi), text_right, Scaled(92, dpi)}, 0);

  const int button_width = Scaled(110, dpi);
  const int button_top = Scaled(100, dpi);
  const int button_bottom = button_top + Scaled(28, dpi);
  const int gap = Scaled(8, dpi);
  g_window.retry = CreateChild(
      L"BUTTON", g_state->texts[kNimvelloTextRetry],
      WS_TABSTOP | BS_DEFPUSHBUTTON,
      {text_right - 2 * button_width - gap, button_top,
       text_right - button_width - gap, button_bottom},
      kRetryButton);
  g_window.exit = CreateChild(
      L"BUTTON", g_state->texts[kNimvelloTextExit], WS_TABSTOP | BS_PUSHBUTTON,
      {text_right - button_width, button_top, text_right, button_bottom},
      kExitButton);
}

void SetStatus(const std::wstring& text) {
  if (g_window.status == nullptr) return;
  ::SetWindowTextW(g_window.status, text.c_str());
  // Lets a screen reader announce the change.
  ::NotifyWinEvent(EVENT_OBJECT_NAMECHANGE, g_window.status, OBJID_CLIENT,
                   CHILDID_SELF);
}

void OfferExit(NimvelloStartupText text) {
  g_window.offers_exit = true;
  CreateStartupWindow();
  SetStatus(g_state->texts[text]);
  if (g_window.window == nullptr) return;
  ::ShowWindow(g_window.retry, SW_SHOW);
  ::ShowWindow(g_window.exit, SW_SHOW);
  ::SetFocus(g_window.retry);
}

void ShowStartupWindow() {
  // Without the window, an app that hangs or fails here would keep running
  // unseen and take every later launch. So it shows for that in any case.
  if (!g_state->startup_window_enabled && !g_window.offers_exit) return;
  if (g_window.closed || StaysHidden()) return;
  CreateStartupWindow();
  if (g_window.window == nullptr) return;
  ::ShowWindow(g_window.window, SW_SHOWNORMAL);
  ::SetForegroundWindow(g_window.window);
}

void RequestAttention(HWND window) {
  FLASHWINFO flash{};
  flash.cbSize = sizeof(flash);
  flash.hwnd = window;
  flash.dwFlags = FLASHW_ALL | FLASHW_TIMERNOFG;
  flash.uCount = 3;
  ::FlashWindowEx(&flash);
}

void CloseStartupWindow() {
  g_window.closed = true;
  ::KillTimer(g_state->receiver, kDelayTimer);
  ::KillTimer(g_state->receiver, kSlowTimer);
  if (g_window.window != nullptr) ::DestroyWindow(g_window.window);
  g_window.window = nullptr;
  g_window.status = nullptr;
  g_window.retry = nullptr;
  g_window.exit = nullptr;
  if (g_window.font != nullptr) ::DeleteObject(g_window.font);
  g_window.font = nullptr;
}

// The main thread may be stuck, so neither button waits for it.
[[noreturn]] void EndProcess() {
  ::TerminateProcess(::GetCurrentProcess(), EXIT_FAILURE);
  // TerminateProcess returns before the process is gone.
  while (true) ::Sleep(INFINITE);
}

void Retry() {
  // Without a receiver, the new process waits for this one to end instead of
  // handing its launch back.
  ::DestroyWindow(g_state->receiver);
  std::wstring command_line = ::GetCommandLineW();
  std::wstring program(MAX_PATH, L'\0');
  while (true) {
    const DWORD length = ::GetModuleFileNameW(
        nullptr, program.data(), static_cast<DWORD>(program.size()));
    if (length < program.size()) {
      program.resize(length);
      break;
    }
    program.resize(program.size() * 2);
  }
  ::SetEnvironmentVariableW(kRetryVariable, L"1");
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (::CreateProcessW(program.c_str(), command_line.data(), nullptr, nullptr,
                       FALSE, 0, nullptr, nullptr, &startup, &process)) {
    ::AllowSetForegroundWindow(process.dwProcessId);
    ::CloseHandle(process.hThread);
    ::CloseHandle(process.hProcess);
  }
  EndProcess();
}

LRESULT CALLBACK StartupProc(HWND window, UINT message, WPARAM wparam,
                             LPARAM lparam) {
  switch (message) {
    case WM_COMMAND:
      if (LOWORD(wparam) == kRetryButton) Retry();
      if (LOWORD(wparam) == kExitButton) EndProcess();
      return 0;
    case WM_CLOSE:
      // Alt+F4. Ignored while the app may still be writing its data normally.
      if (g_window.offers_exit) EndProcess();
      return 0;
    case WM_CTLCOLORSTATIC: {
      // System colors follow high-contrast themes.
      const HDC context = reinterpret_cast<HDC>(wparam);
      ::SetTextColor(context, ::GetSysColor(COLOR_WINDOWTEXT));
      ::SetBkColor(context, ::GetSysColor(COLOR_WINDOW));
      return reinterpret_cast<LRESULT>(::GetSysColorBrush(COLOR_WINDOW));
    }
    case WM_SYSCOLORCHANGE:
    case WM_THEMECHANGED:
      ::InvalidateRect(window, nullptr, TRUE);
      break;
  }
  return ::DefWindowProcW(window, message, wparam, lparam);
}

LRESULT OnLaunch(const COPYDATASTRUCT* data) {
  Arguments arguments;
  if (!Decode(data, &arguments)) return FALSE;
  // The system starts an app at login once for each entry it has. That is no
  // user who wants to see it.
  if (IsAutoStart(arguments)) return TRUE;
  {
    ScopedLock lock(&g_state->lock);
    g_state->launches.push_back(std::move(arguments));
    g_state->launched_again = true;
  }
  if (!g_window.closed) {
    // Still starting. The user is waiting for a sign of life.
    ShowStartupWindow();
    if (g_window.window != nullptr) RequestAttention(g_window.window);
  }
  ::PostMessageW(g_state->bridge, kDeliverLaunches, 0, 0);
  return TRUE;
}

LRESULT CALLBACK ReceiverProc(HWND window, UINT message, WPARAM wparam,
                              LPARAM lparam) {
  switch (message) {
    case WM_COPYDATA:
      return OnLaunch(reinterpret_cast<const COPYDATASTRUCT*>(lparam));
    case WM_TIMER:
      ::KillTimer(window, wparam);
      if (wparam == kDelayTimer) ShowStartupWindow();
      if (wparam == kSlowTimer && !g_window.closed && !g_window.offers_exit) {
        OfferExit(kNimvelloTextSlow);
        ShowStartupWindow();
      }
      return 0;
    case kSetText:
      if (!g_window.closed && !g_window.offers_exit) {
        CreateStartupWindow();
        SetStatus(g_state->texts[wparam]);
      }
      return 0;
    case kShowFailure:
      if (!g_window.closed) {
        ::KillTimer(window, kSlowTimer);
        OfferExit(kNimvelloTextFailed);
        ShowStartupWindow();
      }
      return 0;
    case kHideStartupWindow:
      if (g_window.window != nullptr && StaysHidden()) {
        ::ShowWindow(g_window.window, SW_HIDE);
      }
      return 0;
    case kCloseStartupWindow:
      CloseStartupWindow();
      return 0;
    case kStopReceiving:
      CloseStartupWindow();
      ::DestroyWindow(window);
      ::PostQuitMessage(0);
      return 0;
  }
  return ::DefWindowProcW(window, message, wparam, lparam);
}

void DeliverLaunches() {
  while (g_state->first_frame) {
    Arguments arguments;
    {
      ScopedLock lock(&g_state->lock);
      if (g_state->launches.empty()) return;
      // Without a handler the launch stays queued for one that comes later.
      if (g_state->handler) {
        arguments = std::move(g_state->launches.front());
        g_state->launches.pop_front();
      }
    }
    if (!g_state->handler) {
      // Dart does not handle launches, or not yet. Bring the window forward.
      if (g_state->main_window != nullptr) {
        ::ShowWindow(g_state->main_window,
                     ::IsIconic(g_state->main_window) ? SW_RESTORE : SW_SHOW);
        ::SetForegroundWindow(g_state->main_window);
      }
      return;
    }
    g_state->handler(arguments);
  }
}

LRESULT CALLBACK BridgeProc(HWND window, UINT message, WPARAM wparam,
                            LPARAM lparam) {
  if (message == kDeliverLaunches) {
    DeliverLaunches();
    return 0;
  }
  return ::DefWindowProcW(window, message, wparam, lparam);
}

void RegisterWindowClass(const wchar_t* name, WNDPROC procedure) {
  WNDCLASSW window_class{};
  window_class.lpszClassName = name;
  window_class.lpfnWndProc = procedure;
  window_class.hInstance = ::GetModuleHandleW(nullptr);
  window_class.hCursor = ::LoadCursorW(nullptr, IDC_ARROW);
  window_class.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  ::RegisterClassW(&window_class);
}

HWND CreateMessageWindow(const wchar_t* type, const wchar_t* name) {
  return ::CreateWindowExW(0, type, name, 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
                           ::GetModuleHandleW(nullptr), nullptr);
}

DWORD WINAPI StartupThread(void*) {
  RegisterWindowClass(kReceiverClass, ReceiverProc);
  RegisterWindowClass(kStartupClass, StartupProc);
  g_state->receiver =
      CreateMessageWindow(kReceiverClass, g_state->instance_name.c_str());
  if (g_state->receiver != nullptr) {
    ::SetTimer(g_state->receiver, kDelayTimer, g_state->delay_ms, nullptr);
    ::SetTimer(g_state->receiver, kSlowTimer, g_state->slow_ms, nullptr);
  }
  ::SetEvent(g_state->thread_ready);
  if (g_state->receiver == nullptr) return 0;

  MSG message;
  while (::GetMessageW(&message, nullptr, 0, 0) > 0) {
    // Moves the focus between the buttons with Tab.
    if (g_window.window != nullptr &&
        ::IsDialogMessageW(g_window.window, &message)) {
      continue;
    }
    ::TranslateMessage(&message);
    ::DispatchMessageW(&message);
  }
  return 0;
}

void PostToStartupThread(UINT message, WPARAM wparam = 0) {
  if (g_state != nullptr && g_state->receiver != nullptr) {
    ::PostMessageW(g_state->receiver, message, wparam, 0);
  }
}

}  // namespace

bool ClaimInstance(const std::wstring& app_id, const void* owner,
                   LaunchHandler handler) {
  if (g_state == nullptr || g_state->receiver == nullptr ||
      g_state->app_id != app_id) {
    return false;
  }
  g_state->handler = std::move(handler);
  g_state->handler_owner = owner;
  ::PostMessageW(g_state->bridge, kDeliverLaunches, 0, 0);
  return true;
}

void ReleaseInstanceHandler(const void* owner) {
  if (g_state == nullptr || g_state->handler_owner != owner) return;
  g_state->handler = nullptr;
  g_state->handler_owner = nullptr;
}

void SetStartHidden(bool hidden) {
  if (g_state == nullptr) return;
  {
    ScopedLock lock(&g_state->lock);
    g_state->start_hidden = hidden;
  }
  if (hidden) PostToStartupThread(kHideStartupWindow);
}

bool StartsHidden() { return g_state != nullptr && StaysHidden(); }

void SetStage(int stage) {
  if (stage < kNimvelloTextStarting || stage > kNimvelloTextAlmostReady) return;
  PostToStartupThread(kSetText, static_cast<WPARAM>(stage));
}

void ReportFailure() { PostToStartupThread(kShowFailure); }

}  // namespace nimvello_desktop

using nimvello_desktop::g_state;

NimvelloStartupResult NimvelloStartupBegin(
    const NimvelloStartupOptions* options) {
  using namespace nimvello_desktop;
  if (g_state != nullptr) return kNimvelloStartupPrimary;
  // A runner without an ID has nothing to arbitrate with, and Dart falls back
  // to its own claim.
  if (options == nullptr || options->app_id == nullptr ||
      options->app_id[0] == L'\0') {
    return kNimvelloStartupPrimary;
  }

  const std::wstring instance_name = InstanceName(options->app_id);
  // Local: one instance for each signed-in session.
  const HANDLE mutex =
      ::CreateMutexW(nullptr, FALSE, (L"Local\\" + instance_name).c_str());
  // This fails when the owner runs with higher rights, for example as
  // administrator. Such a process does not accept our arguments either.
  if (mutex == nullptr) return kNimvelloStartupForwardFailed;
  const NimvelloStartupResult result = Arbitrate(mutex, instance_name);
  if (result != kNimvelloStartupPrimary) {
    ::CloseHandle(mutex);
    return result;
  }

  g_state = new State();
  g_state->instance_mutex = mutex;
  g_state->instance_name = instance_name;
  g_state->app_id = options->app_id;
  g_state->app_name = options->app_name == nullptr ? L"" : options->app_name;
  g_state->icon_resource = options->icon_resource;
  g_state->startup_window_enabled = !options->disable_startup_window;
  if (options->startup_window_delay_ms != 0) {
    g_state->delay_ms = options->startup_window_delay_ms;
  }
  if (options->slow_start_ms != 0) g_state->slow_ms = options->slow_start_ms;
  for (int i = 0; i < kNimvelloTextCount; i++) {
    g_state->texts[i] =
        options->texts[i] == nullptr ? kDefaultTexts[i] : options->texts[i];
  }
  g_state->auto_start_argument = options->auto_start_argument == nullptr
                                     ? L"--autostart"
                                     : options->auto_start_argument;
  g_state->auto_start = IsAutoStart(CurrentArguments());
  g_state->start_hidden = options->start_hidden != FALSE;
  g_state->launched_again =
      ::GetEnvironmentVariableW(kRetryVariable, nullptr, 0) != 0;
  ::SetEnvironmentVariableW(kRetryVariable, nullptr);

  RegisterWindowClass(kBridgeClass, BridgeProc);
  g_state->bridge = CreateMessageWindow(kBridgeClass, nullptr);

  g_state->thread_ready = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  g_state->thread =
      ::CreateThread(nullptr, 0, StartupThread, nullptr, 0, nullptr);
  if (g_state->thread != nullptr) {
    ::WaitForSingleObject(g_state->thread_ready, kThreadReadyTimeoutMs);
  }
  return kNimvelloStartupPrimary;
}

void NimvelloStartupFirstFrame(HWND window) {
  using namespace nimvello_desktop;
  if (g_state == nullptr) {
    ::ShowWindow(window, SW_SHOWNORMAL);
    return;
  }
  if (g_state->first_frame) return;
  g_state->first_frame = true;
  g_state->main_window = window;
  if (!StartsHidden()) {
    // Before the startup window closes, so that the app never leaves the
    // screen or the taskbar in between.
    ::ShowWindow(window, SW_SHOWNORMAL);
    ::SetForegroundWindow(window);
  }
  PostToStartupThread(kCloseStartupWindow);
  ::PostMessageW(g_state->bridge, kDeliverLaunches, 0, 0);
}

void NimvelloStartupFailed(void) {
  using namespace nimvello_desktop;
  if (g_state == nullptr || g_state->receiver == nullptr || StaysHidden()) {
    return;
  }
  ReportFailure();
  // Retry and Exit both end the process from the startup thread.
  ::WaitForSingleObject(g_state->thread, INFINITE);
}

void NimvelloStartupEnd(void) {
  using namespace nimvello_desktop;
  if (g_state == nullptr || g_state->thread == nullptr) return;
  // Flutter's runner calls its OnDestroy once before it creates the window.
  if (!g_state->first_frame) return;
  g_state->handler = nullptr;
  g_state->main_window = nullptr;
  PostToStartupThread(kStopReceiving);
  ::WaitForSingleObject(g_state->thread, kThreadReadyTimeoutMs);
  // The mutex stays held until the process is gone, so a launch in between
  // waits instead of running beside this one.
}
