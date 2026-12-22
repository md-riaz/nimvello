// Runs the startup code in real processes. The executable starts copies of
// itself that behave like a Flutter runner, with the engine replaced by timers,
// and checks their windows, exit codes, and delivered launches.
//
//   startup_test.exe           run every test
//   startup_test.exe <name>    run the tests whose name contains <name>

#include <windows.h>

#include <algorithm>
#include <cstdio>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "../startup_internal.h"

namespace {

constexpr wchar_t kChildVariable[] = L"NIMVELLO_TEST_CHILD";
constexpr wchar_t kMainClass[] = L"NimvelloTestMain";
constexpr wchar_t kStartupClass[] = L"NimvelloDesktopStartup";
constexpr DWORD kWaitMs = 8000;

using Settings = std::map<std::wstring, std::wstring>;

std::wstring Variable(const wchar_t* name) {
  wchar_t value[1024];
  const DWORD length = ::GetEnvironmentVariableW(name, value, 1024);
  return length == 0 || length >= 1024 ? L"" : std::wstring(value, length);
}

int Number(const wchar_t* name) { return ::_wtoi(Variable(name).c_str()); }

// ---------------------------------------------------------------------------
// The child: a runner without Flutter.
// ---------------------------------------------------------------------------

constexpr UINT_PTR kClaimTimer = 1;
constexpr UINT_PTR kFrameTimer = 2;

std::wstring g_log;

// One line for each event, readable by the parent while the child runs.
void Log(const std::wstring& line) {
  const HANDLE file = ::CreateFileW(
      g_log.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE,
      nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  const std::wstring text = line + L"\n";
  DWORD written = 0;
  ::WriteFile(file, text.data(),
              static_cast<DWORD>(text.size() * sizeof(wchar_t)), &written,
              nullptr);
  ::CloseHandle(file);
}

void Claim() {
  const bool claimed = nimvello_desktop::ClaimInstance(
      L"test.app", nullptr, [](const std::vector<std::wstring>& arguments) {
        std::wstring line = L"launch";
        for (const std::wstring& argument : arguments) line += L"|" + argument;
        Log(line);
      });
  Log(claimed ? L"claimed" : L"not claimed");
  if (Number(L"KEEP_HIDDEN") != 0) nimvello_desktop::SetStartHidden(true);
  if (Number(L"NO_TRAY") != 0) nimvello_desktop::SetStartHidden(false);
  Log(nimvello_desktop::StartsHidden() ? L"starts hidden" : L"starts visible");
  if (Number(L"STAGE") != 0) nimvello_desktop::SetStage(Number(L"STAGE"));
  if (Number(L"DART_FAILS") != 0) nimvello_desktop::ReportFailure();
}

LRESULT CALLBACK ChildProc(HWND window, UINT message, WPARAM wparam,
                           LPARAM lparam) {
  switch (message) {
    case WM_TIMER:
      ::KillTimer(window, wparam);
      if (wparam == kClaimTimer) Claim();
      if (wparam == kFrameTimer) {
        NimvelloStartupFirstFrame(window);
        Log(::IsWindowVisible(window) ? L"frame visible" : L"frame hidden");
      }
      return 0;
    case WM_DESTROY:
      NimvelloStartupEnd();
      Log(L"closing");
      // Shutting the engine down blocks the main thread.
      ::Sleep(Number(L"SHUTDOWN_MS"));
      ::PostQuitMessage(0);
      return 0;
  }
  return ::DefWindowProcW(window, message, wparam, lparam);
}

int RunChild() {
  g_log = Variable(L"LOG");
  NimvelloStartupOptions options{};
  options.app_id = L"test.app";
  options.app_name = L"Test App";
  options.startup_window_delay_ms = Number(L"DELAY_MS");
  options.slow_start_ms = Number(L"SLOW_MS");
  options.start_hidden = Number(L"START_HIDDEN");
  options.disable_startup_window = Number(L"NO_STARTUP_WINDOW");
  const NimvelloStartupResult result = NimvelloStartupBegin(&options);
  if (result == kNimvelloStartupForwarded) return EXIT_SUCCESS;
  if (result == kNimvelloStartupForwardFailed) return EXIT_FAILURE;
  Log(L"primary");

  // Win32Window::Create of Flutter's runner starts with a Destroy, which calls
  // the OnDestroy that ends the startup support.
  NimvelloStartupEnd();

  // Creating the engine blocks the main thread.
  ::Sleep(Number(L"ENGINE_MS"));
  if (Number(L"ENGINE_FAILS") != 0) {
    NimvelloStartupFailed();
    return EXIT_FAILURE;
  }

  WNDCLASSW window_class{};
  window_class.lpszClassName = kMainClass;
  window_class.lpfnWndProc = ChildProc;
  window_class.hInstance = ::GetModuleHandleW(nullptr);
  ::RegisterClassW(&window_class);
  const HWND window = ::CreateWindowExW(
      0, kMainClass, L"Test App", WS_OVERLAPPEDWINDOW, 0, 0, 400, 300, nullptr,
      nullptr, window_class.hInstance, nullptr);
  if (Number(L"CLAIM_MS") >= 0) {
    ::SetTimer(window, kClaimTimer, Number(L"CLAIM_MS") + 1, nullptr);
  }
  if (Number(L"FRAME_MS") >= 0) {
    ::SetTimer(window, kFrameTimer, Number(L"FRAME_MS") + 1, nullptr);
  }
  MSG message;
  while (::GetMessageW(&message, nullptr, 0, 0) > 0) {
    ::TranslateMessage(&message);
    ::DispatchMessageW(&message);
  }
  Log(L"ended");
  ::Sleep(Number(L"EXIT_MS"));
  return EXIT_SUCCESS;
}

// ---------------------------------------------------------------------------
// The parent: the tests.
// ---------------------------------------------------------------------------

int g_failures = 0;

void Expect(bool condition, const char* what) {
  if (condition) return;
  g_failures++;
  std::printf("    FAILED: %s\n", what);
}

bool WaitUntil(const std::function<bool()>& condition, DWORD timeout = kWaitMs) {
  const ULONGLONG deadline = ::GetTickCount64() + timeout;
  while (!condition()) {
    if (::GetTickCount64() > deadline) return false;
    ::Sleep(10);
  }
  return true;
}

class Child {
 public:
  Child(const std::wstring& log, Settings settings,
        const std::wstring& arguments) {
    settings[kChildVariable] = L"1";
    settings[L"LOG"] = log;
    for (const auto& [name, value] : settings) {
      ::SetEnvironmentVariableW(name.c_str(), value.c_str());
    }
    wchar_t program[MAX_PATH];
    ::GetModuleFileNameW(nullptr, program, MAX_PATH);
    std::wstring command = L"\"" + std::wstring(program) + L"\" " + arguments;
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    ::CreateProcessW(program, command.data(), nullptr, nullptr, FALSE, 0,
                     nullptr, nullptr, &startup, &process_);
    for (const auto& [name, value] : settings) {
      ::SetEnvironmentVariableW(name.c_str(), nullptr);
    }
  }

  ~Child() {
    ::TerminateProcess(process_.hProcess, 99);
    ::WaitForSingleObject(process_.hProcess, kWaitMs);
    ::CloseHandle(process_.hProcess);
    ::CloseHandle(process_.hThread);
  }

  Child(const Child&) = delete;
  Child& operator=(const Child&) = delete;

  bool Running() const {
    return ::WaitForSingleObject(process_.hProcess, 0) == WAIT_TIMEOUT;
  }

  // The exit code, or -1 when the process does not end in time.
  int ExitCode() const {
    if (::WaitForSingleObject(process_.hProcess, 2 * kWaitMs) !=
        WAIT_OBJECT_0) {
      return -1;
    }
    DWORD code = 0;
    ::GetExitCodeProcess(process_.hProcess, &code);
    return static_cast<int>(code);
  }

  HWND VisibleWindow(const wchar_t* window_class) const {
    struct Search {
      DWORD process;
      const wchar_t* window_class;
      HWND found;
    } search{process_.dwProcessId, window_class, nullptr};
    ::EnumWindows(
        [](HWND window, LPARAM parameter) -> BOOL {
          auto* search = reinterpret_cast<Search*>(parameter);
          DWORD process = 0;
          ::GetWindowThreadProcessId(window, &process);
          wchar_t name[64];
          ::GetClassNameW(window, name, 64);
          if (process != search->process || !::IsWindowVisible(window) ||
              std::wstring(name) != search->window_class) {
            return TRUE;
          }
          search->found = window;
          return FALSE;
        },
        reinterpret_cast<LPARAM>(&search));
    return search.found;
  }

  HWND StartupWindow() const { return VisibleWindow(kStartupClass); }
  HWND MainWindow() const { return VisibleWindow(kMainClass); }

 private:
  PROCESS_INFORMATION process_{};
};

std::vector<std::wstring> Texts(HWND parent) {
  std::vector<std::wstring> texts;
  ::EnumChildWindows(
      parent,
      [](HWND child, LPARAM parameter) -> BOOL {
        wchar_t text[256];
        if (::IsWindowVisible(child)) {
          ::GetWindowTextW(child, text, 256);
          reinterpret_cast<std::vector<std::wstring>*>(parameter)
              ->emplace_back(text);
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&texts));
  return texts;
}

bool HasText(HWND parent, const std::wstring& text) {
  const std::vector<std::wstring> texts = Texts(parent);
  return std::find(texts.begin(), texts.end(), text) != texts.end();
}

void Click(HWND parent, const wchar_t* text) {
  const HWND button = ::FindWindowExW(parent, nullptr, L"BUTTON", text);
  Expect(button != nullptr, "the button exists");
  ::PostMessageW(button, BM_CLICK, 0, 0);
}

class Test {
 public:
  Test() {
    wchar_t folder[MAX_PATH];
    wchar_t file[MAX_PATH];
    ::GetTempPathW(MAX_PATH, folder);
    ::GetTempFileNameW(folder, L"nim", 0, file);
    log_ = file;
  }
  ~Test() { ::DeleteFileW(log_.c_str()); }

  const std::wstring& log() const { return log_; }

  int Count(const std::wstring& line) const {
    const HANDLE file = ::CreateFileW(
        log_.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
        OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return 0;
    std::wstring text(65536, L'\0');
    DWORD read = 0;
    ::ReadFile(file, text.data(),
               static_cast<DWORD>(text.size() * sizeof(wchar_t)), &read,
               nullptr);
    ::CloseHandle(file);
    text.resize(read / sizeof(wchar_t));
    text = L"\n" + text;
    int count = 0;
    const std::wstring wanted = L"\n" + line + L"\n";
    for (size_t at = text.find(wanted); at != std::wstring::npos;
         at = text.find(wanted, at + 1)) {
      count++;
    }
    return count;
  }

  bool WaitFor(const std::wstring& line, int count = 1) const {
    return WaitUntil([&] { return Count(line) >= count; });
  }

 private:
  std::wstring log_;
};

void NormalLaunch() {
  Test test;
  Child app(test.log(), {{L"ENGINE_MS", L"700"}, {L"DELAY_MS", L"50"}}, L"");
  Expect(WaitUntil([&] { return app.StartupWindow() != nullptr; }, 600),
         "the startup window shows while the main thread is blocked");
  const HWND startup = app.StartupWindow();
  Expect(HasText(startup, L"Test App"), "it names the app");
  Expect(HasText(startup, L"Starting\u2026"), "it says the app is starting");
  Expect(!HasText(startup, L"Exit"), "it has no buttons yet");
  Expect((::GetWindowLongW(startup, GWL_EXSTYLE) & WS_EX_APPWINDOW) != 0,
         "it has a taskbar button");
  Expect((::GetWindowLongW(startup, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) != 0,
         "nativeapi does not take it for the app's window");
  Expect(app.MainWindow() == nullptr, "the main window waits for its frame");
  Expect(test.WaitFor(L"frame visible"), "the first frame shows the window");
  Expect(WaitUntil([&] { return app.StartupWindow() == nullptr; }),
         "the startup window closes");
  Expect(app.MainWindow() != nullptr, "the main window stays");
}

void FastLaunch() {
  Test test;
  Child app(test.log(), {{L"DELAY_MS", L"3000"}}, L"");
  bool flashed = false;
  Expect(WaitUntil([&] {
           flashed = flashed || app.StartupWindow() != nullptr;
           return test.Count(L"frame visible") == 1;
         }),
         "the first frame shows the window");
  Expect(!flashed, "the startup window never shows");
}

void AutoStart() {
  Test test;
  Child app(test.log(),
            {{L"ENGINE_MS", L"300"}, {L"DELAY_MS", L"20"}, {L"SLOW_MS", L"150"}},
            L"--autostart");
  bool shown = false;
  Expect(WaitUntil([&] {
           shown = shown || app.StartupWindow() != nullptr;
           return test.Count(L"frame hidden") == 1;
         }),
         "the first frame leaves the window hidden");
  Expect(test.WaitFor(L"starts hidden"), "Dart knows it is hidden");
  Expect(!shown, "the startup window never shows");
  Expect(app.MainWindow() == nullptr, "there is no visible main window");
  Expect(app.Running(), "the app keeps running");
}

void AutoStartThenUser() {
  Test test;
  Child app(test.log(), {{L"ENGINE_MS", L"800"}, {L"DELAY_MS", L"20"}},
            L"--autostart");
  Expect(test.WaitFor(L"primary"), "the app owns the instance");
  Child second(test.log(), {}, L"");
  Expect(second.ExitCode() == 0, "the second launch succeeds");
  Expect(app.StartupWindow() != nullptr, "the user now sees it starting");
  Expect(test.WaitFor(L"frame visible"), "the first frame shows the window");
  Expect(test.WaitFor(L"starts visible"), "Dart knows it is visible");
}

void SecondAutoStart() {
  Test test;
  Child app(test.log(), {}, L"--autostart");
  Expect(test.WaitFor(L"frame hidden"), "the app runs in the background");
  Child second(test.log(), {}, L"--autostart");
  Expect(second.ExitCode() == 0, "a second login entry exits with success");
  ::Sleep(200);
  Expect(app.MainWindow() == nullptr, "it does not open the window");
  Expect(test.Count(L"launch|--autostart") == 0, "Dart does not hear of it");
}

void StartHiddenWithoutTray() {
  Test test;
  Child app(test.log(),
            {{L"START_HIDDEN", L"1"}, {L"NO_TRAY", L"1"}, {L"FRAME_MS", L"300"}},
            L"");
  Expect(test.WaitFor(L"frame visible"), "an app without a tray shows itself");
}

void StartHidden() {
  Test test;
  Child app(test.log(),
            {{L"START_HIDDEN", L"1"}, {L"ENGINE_MS", L"300"}, {L"DELAY_MS", L"20"}},
            L"");
  bool shown = false;
  Expect(WaitUntil([&] {
           shown = shown || app.StartupWindow() != nullptr;
           return test.Count(L"frame hidden") == 1;
         }),
         "the first frame leaves the window hidden");
  Expect(!shown, "the startup window never shows");
}

void KeepHiddenLaunch() {
  Test test;
  Child app(test.log(),
            {{L"KEEP_HIDDEN", L"1"},
             {L"ENGINE_MS", L"400"},
             {L"DELAY_MS", L"20"},
             {L"FRAME_MS", L"1500"}},
            L"");
  Expect(WaitUntil([&] { return app.StartupWindow() != nullptr; }),
         "the startup window shows before Dart decides");
  Expect(WaitUntil([&] { return app.StartupWindow() == nullptr; }),
         "it goes away when Dart starts the app in the tray");
  Expect(test.Count(L"frame hidden") == 0, "that is before the first frame");
  Expect(test.WaitFor(L"frame hidden"), "the main window stays hidden");
  Expect(test.WaitFor(L"starts hidden"), "Dart knows it is hidden");
}

void EarlyLaunches() {
  Test test;
  Child app(test.log(), {{L"ENGINE_MS", L"900"}, {L"FRAME_MS", L"300"}}, L"");
  Expect(test.WaitFor(L"primary"), "the app owns the instance");
  Child link(test.log(), {}, L"myapp://open/1 \"two words\" \u09AC\u09BE");
  Expect(link.ExitCode() == 0, "a launch during startup succeeds");
  Child plain(test.log(), {}, L"");
  Expect(plain.ExitCode() == 0, "a launch without arguments succeeds");
  Expect(test.Count(L"launch") == 0, "nothing is delivered before the frame");

  const std::wstring expected = L"launch|myapp://open/1|two words|\u09AC\u09BE";
  Expect(test.WaitFor(expected), "the arguments arrive unchanged");
  Expect(test.WaitFor(L"launch"), "the empty launch arrives");
  ::Sleep(300);
  Expect(test.Count(expected) == 1, "the arguments arrive once");
  Expect(test.Count(L"launch") == 1, "the empty launch arrives once");
  Expect(test.Count(L"primary") == 1, "there was one primary");
}

void SecondLaunchHasNoWindow() {
  Test test;
  Child app(test.log(), {}, L"");
  Expect(test.WaitFor(L"frame visible"), "the app is running");
  Child second(test.log(), {}, L"again");
  bool shown = false;
  WaitUntil([&] {
    shown = shown || second.StartupWindow() != nullptr ||
            second.MainWindow() != nullptr;
    return !second.Running();
  });
  Expect(second.ExitCode() == 0, "the second launch succeeds");
  Expect(!shown, "the second launch never shows a window");
  Expect(test.WaitFor(L"launch|again"), "its arguments are delivered");
}

void SimultaneousLaunches() {
  for (int round = 0; round < 5; round++) {
    Test test;
    std::vector<std::unique_ptr<Child>> apps;
    for (int i = 0; i < 6; i++) {
      apps.push_back(std::make_unique<Child>(
          test.log(), Settings{{L"FRAME_MS", L"50"}}, L"n" + std::to_wstring(i)));
    }
    int succeeded = 0;
    int running = 0;
    WaitUntil([&] {
      return std::count_if(apps.begin(), apps.end(), [](const auto& app) {
               return app->Running();
             }) == 1;
    });
    for (const auto& app : apps) {
      if (app->Running()) {
        running++;
      } else if (app->ExitCode() == 0) {
        succeeded++;
      }
    }
    Expect(running == 1, "one process stays");
    Expect(succeeded == 5, "the others forward and succeed");
    Expect(test.Count(L"primary") == 1, "one process owned the instance");
    Expect(WaitUntil([&] {
             int delivered = 0;
             for (int i = 0; i < 6; i++) {
               delivered += test.Count(L"launch|n" + std::to_wstring(i));
             }
             return delivered == 5;
           }),
           "each forwarded launch is delivered once");
  }
}

void LaunchWhileExiting() {
  Test test;
  Child first(test.log(), {{L"EXIT_MS", L"600"}}, L"");
  Expect(test.WaitFor(L"frame visible"), "the app is running");
  ::PostMessageW(first.MainWindow(), WM_CLOSE, 0, 0);
  Expect(test.WaitFor(L"ended"), "the app is exiting");
  Child next(test.log(), {}, L"");
  Expect(test.WaitFor(L"primary", 2), "the next launch takes over");
  Expect(!first.Running(), "it waited for the first process to end");
  Expect(test.WaitFor(L"frame visible", 2), "it starts normally");
}

void LaunchWhileClosing() {
  Test test;
  Child first(test.log(), {{L"SHUTDOWN_MS", L"600"}}, L"");
  Expect(test.WaitFor(L"frame visible"), "the app is running");
  ::PostMessageW(first.MainWindow(), WM_CLOSE, 0, 0);
  Expect(test.WaitFor(L"closing"), "the engine is shutting down");
  Child next(test.log(), {}, L"myapp://open");
  Expect(test.WaitFor(L"frame visible", 2), "the next launch is not lost");
  Expect(!first.Running(), "it waited for the first process to end");
}

void LaunchAfterCrash() {
  Test test;
  { Child first(test.log(), {}, L""); test.WaitFor(L"frame visible"); }
  Child next(test.log(), {}, L"");
  Expect(test.WaitFor(L"primary", 2), "a killed owner does not block a launch");
}

void ForeignMessagesAreRejected() {
  Test test;
  Child app(test.log(), {}, L"");
  Expect(test.WaitFor(L"frame visible"), "the app is running");
  const HWND receiver =
      ::FindWindowExW(HWND_MESSAGE, nullptr, L"NimvelloDesktopReceiver",
                      L"nimvello_desktop.test.app");
  Expect(receiver != nullptr, "the receiver exists");
  wchar_t text[] = {L'a', L'b'};
  COPYDATASTRUCT wrong_id{1, sizeof(text), text};
  COPYDATASTRUCT unterminated{0x4E564C31, sizeof(text), text};
  COPYDATASTRUCT odd{0x4E564C31, 3, text};
  std::vector<wchar_t> large(40000, L'a');
  large.back() = L'\0';
  COPYDATASTRUCT oversized{
      0x4E564C31, static_cast<DWORD>(large.size() * sizeof(wchar_t)),
      large.data()};
  for (COPYDATASTRUCT* data : {&wrong_id, &unterminated, &odd, &oversized}) {
    Expect(::SendMessageW(receiver, WM_COPYDATA, 0,
                          reinterpret_cast<LPARAM>(data)) == FALSE,
           "a malformed message is refused");
  }
  Expect(app.Running(), "the app keeps running");
}

void Stages() {
  Test test;
  Child app(test.log(),
            {{L"DELAY_MS", L"20"}, {L"STAGE", L"2"}, {L"FRAME_MS", L"1500"}},
            L"");
  Expect(WaitUntil([&] {
           return HasText(app.StartupWindow(), L"Restoring your session\u2026");
         }),
         "the startup window shows the stage");
}

void SlowStart() {
  Test test;
  Child app(test.log(),
            {{L"DELAY_MS", L"20"}, {L"SLOW_MS", L"200"}, {L"FRAME_MS", L"1500"}},
            L"");
  Expect(WaitUntil([&] { return HasText(app.StartupWindow(), L"Try again"); }),
         "a slow start offers a way out");
  Expect(test.WaitFor(L"frame visible"), "it can still finish");
  Expect(WaitUntil([&] { return app.StartupWindow() == nullptr; }),
         "the startup window closes");
}

void FailedEngine() {
  Test test;
  Child app(test.log(), {{L"ENGINE_FAILS", L"1"}}, L"");
  Expect(WaitUntil([&] {
           return HasText(app.StartupWindow(), L"The app could not start.");
         }),
         "the failure is visible");
  Expect(app.Running(), "it waits for the user");
  Click(app.StartupWindow(), L"Exit");
  Expect(app.ExitCode() == EXIT_FAILURE, "Exit ends the process");
}

void FailedHiddenEngine() {
  Test test;
  Child app(test.log(), {{L"ENGINE_FAILS", L"1"}}, L"--autostart");
  Expect(app.ExitCode() == EXIT_FAILURE, "a hidden launch fails quietly");
}

void FailedDart() {
  Test test;
  Child app(test.log(), {{L"DART_FAILS", L"1"}, {L"FRAME_MS", L"-1"}}, L"");
  Expect(WaitUntil([&] {
           return HasText(app.StartupWindow(), L"The app could not start.");
         }),
         "a failure in Dart is visible");
  Expect(app.MainWindow() == nullptr, "no empty main window shows");
}

void FailedDartWithoutStartupWindow() {
  Test test;
  Child app(test.log(),
            {{L"NO_STARTUP_WINDOW", L"1"},
             {L"DART_FAILS", L"1"},
             {L"CLAIM_MS", L"300"},
             {L"FRAME_MS", L"-1"}},
            L"");
  Expect(test.WaitFor(L"primary"), "the app is starting");
  Expect(app.StartupWindow() == nullptr, "a normal start shows no window");
  Expect(WaitUntil([&] {
           return HasText(app.StartupWindow(), L"The app could not start.");
         }),
         "a failure does, or the user could not end the process");
}

// Ends the process that owns the instance, for one that the test did not start.
void EndOwner() {
  const HWND receiver =
      ::FindWindowExW(HWND_MESSAGE, nullptr, L"NimvelloDesktopReceiver",
                      L"nimvello_desktop.test.app");
  DWORD process = 0;
  ::GetWindowThreadProcessId(receiver, &process);
  const HANDLE handle =
      ::OpenProcess(PROCESS_TERMINATE | SYNCHRONIZE, FALSE, process);
  Expect(handle != nullptr, "the new process is running");
  ::TerminateProcess(handle, 0);
  ::WaitForSingleObject(handle, kWaitMs);
  ::CloseHandle(handle);
}

void RetryStartsAgain() {
  Test test;
  Child app(test.log(), {{L"ENGINE_FAILS", L"1"}}, L"myapp://open");
  Expect(WaitUntil([&] { return app.StartupWindow() != nullptr; }),
         "the failure is visible");
  Click(app.StartupWindow(), L"Try again");
  Expect(app.ExitCode() == EXIT_FAILURE, "the failed process ends");
  Expect(test.WaitFor(L"primary", 2), "a new process owns the instance");
  EndOwner();  // It fails the same way.
}

void RetryAfterLogin() {
  Test test;
  Child app(test.log(), {{L"ENGINE_MS", L"800"}, {L"ENGINE_FAILS", L"1"}},
            L"--autostart");
  Expect(test.WaitFor(L"primary"), "the app starts at login");
  Child second(test.log(), {}, L"");
  Expect(WaitUntil([&] {
           return HasText(app.StartupWindow(), L"The app could not start.");
         }),
         "the user opens it and sees the failure");
  Click(app.StartupWindow(), L"Try again");
  Expect(app.ExitCode() == EXIT_FAILURE, "the failed process ends");
  Expect(WaitUntil([&] {
           const HWND window = ::FindWindowW(kStartupClass, nullptr);
           return window != nullptr && ::IsWindowVisible(window);
         }),
         "the new process is visible although it has the login argument");
  EndOwner();
}

void AnotherAppId() {
  Test test;
  Expect(!nimvello_desktop::ClaimInstance(L"test.app", nullptr, nullptr),
         "Dart can't claim without the runner");
  NimvelloStartupOptions options{};
  Expect(NimvelloStartupBegin(&options) == kNimvelloStartupPrimary,
         "a runner without an app ID still starts");
  options.app_id = L"parent.app";
  options.app_name = L"Parent";
  options.disable_startup_window = TRUE;
  Expect(NimvelloStartupBegin(&options) == kNimvelloStartupPrimary,
         "an app ID is claimed");
  Expect(!nimvello_desktop::ClaimInstance(L"test.app", nullptr, nullptr),
         "Dart can't claim a different app ID");
  Expect(nimvello_desktop::ClaimInstance(L"parent.app", nullptr, nullptr),
         "Dart can claim the same app ID");
  NimvelloStartupEnd();
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  if (!Variable(kChildVariable).empty()) return RunChild();

  const std::vector<std::pair<std::wstring, void (*)()>> tests = {
      {L"normal launch", NormalLaunch},
      {L"fast launch", FastLaunch},
      {L"auto-start", AutoStart},
      {L"auto-start, then a user launch", AutoStartThenUser},
      {L"second auto-start", SecondAutoStart},
      {L"start in the tray", StartHidden},
      {L"start in the tray, without a tray", StartHiddenWithoutTray},
      {L"start in the tray, decided in Dart", KeepHiddenLaunch},
      {L"launches during startup", EarlyLaunches},
      {L"second launch", SecondLaunchHasNoWindow},
      {L"simultaneous launches", SimultaneousLaunches},
      {L"launch while closing", LaunchWhileClosing},
      {L"launch while exiting", LaunchWhileExiting},
      {L"launch after a crash", LaunchAfterCrash},
      {L"foreign messages", ForeignMessagesAreRejected},
      {L"stages", Stages},
      {L"slow start", SlowStart},
      {L"failed engine", FailedEngine},
      {L"failed engine, hidden", FailedHiddenEngine},
      {L"failure in Dart", FailedDart},
      {L"failure in Dart, no startup window", FailedDartWithoutStartupWindow},
      {L"retry", RetryStartsAgain},
      {L"retry after login", RetryAfterLogin},
      {L"app IDs", AnotherAppId},
  };
  int run = 0;
  for (const auto& [name, body] : tests) {
    if (argc > 1 && name.find(argv[1]) == std::wstring::npos) continue;
    const int before = g_failures;
    body();
    run++;
    std::printf("%s %ls\n", g_failures == before ? "ok    " : "FAILED",
                name.c_str());
    std::fflush(stdout);
  }
  std::printf("%d tests, %d failed checks\n", run, g_failures);
  return g_failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
