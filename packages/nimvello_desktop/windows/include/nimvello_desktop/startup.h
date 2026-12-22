#ifndef NIMVELLO_DESKTOP_STARTUP_H_
#define NIMVELLO_DESKTOP_STARTUP_H_

// Startup support for a Flutter Windows runner. Call it from the runner itself,
// because it does its work before a Flutter engine or window exists:
//
//   - One process owns the app. A second launch hands its arguments to that
//     process and exits without creating an engine or a window.
//   - A small native window says that the app is starting until Flutter has
//     drawn its first frame.
//   - An auto-start launch stays hidden.
//
// See docs/packages/desktop.md for the changes to make in the runner.

#include <windows.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define NIMVELLO_DESKTOP_EXPORT __declspec(dllexport)
#else
#define NIMVELLO_DESKTOP_EXPORT __declspec(dllimport)
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef enum NimvelloStartupResult {
  // This process owns the app. Carry on and create the Flutter window.
  kNimvelloStartupPrimary = 0,
  // Another process owns the app and has accepted the arguments. Exit with
  // success.
  kNimvelloStartupForwarded = 1,
  // Another process owns the app but did not accept the arguments. Exit with
  // failure, and do not create a window.
  kNimvelloStartupForwardFailed = 2,
} NimvelloStartupResult;

// Texts of the startup window. Leave an entry null for the English default.
typedef enum NimvelloStartupText {
  // One text for each value of the Dart enum StartupStage, in the same order.
  kNimvelloTextStarting = 0,
  kNimvelloTextLoadingData,
  kNimvelloTextRestoringSession,
  kNimvelloTextAlmostReady,
  // Shown after slow_start_ms, together with the two buttons.
  kNimvelloTextSlow,
  // Shown when the app reports that it could not start.
  kNimvelloTextFailed,
  kNimvelloTextRetry,
  kNimvelloTextExit,
  kNimvelloTextCount,
} NimvelloStartupText;

typedef struct NimvelloStartupOptions {
  // The same value as DesktopConfig.appId. Required.
  const wchar_t* app_id;
  // Shown in the startup window and on its taskbar button. Required.
  const wchar_t* app_name;
  // The same value as DesktopConfig.autoStartArgument. Null means
  // "--autostart".
  const wchar_t* auto_start_argument;
  // The same value as DesktopConfig.startHidden. Without it, the startup window
  // shows until Dart says that the app starts in the tray.
  BOOL start_hidden;
  // Icon resource of the runner, usually IDI_APP_ICON. Zero shows no icon.
  int icon_resource;
  // Keeps the startup window away while the app starts normally. It still shows
  // when the start is slow or fails, because the user would have no way out of a
  // process that has no window.
  BOOL disable_startup_window;
  // How long to wait before the startup window appears. A launch whose first
  // frame comes sooner never shows it. Zero means 50 ms, because Windows has
  // already spent time on loading the process when this starts to count.
  UINT startup_window_delay_ms;
  // When to offer Retry and Exit. Zero means 20 seconds.
  UINT slow_start_ms;
  const wchar_t* texts[kNimvelloTextCount];
} NimvelloStartupOptions;

// Decides which process owns the app. Call it first in wWinMain, before COM and
// before the Flutter engine. The strings in |options| are copied.
NIMVELLO_DESKTOP_EXPORT NimvelloStartupResult
NimvelloStartupBegin(const NimvelloStartupOptions* options);

// Reports that Flutter has drawn its first frame. Call it from the engine's
// next-frame callback, in place of showing the window. It shows |window| unless
// the launch should stay hidden, and then closes the startup window.
NIMVELLO_DESKTOP_EXPORT void NimvelloStartupFirstFrame(HWND window);

// Reports that the runner could not create its engine or window. In a launch
// the user can see, this shows the failure and waits until they choose Retry or
// Exit, either of which ends the process. In a hidden launch it returns at once.
NIMVELLO_DESKTOP_EXPORT void NimvelloStartupFailed(void);

// Stops accepting launches. Call it when the main window is destroyed, before
// the engine shuts down, because that takes a moment in which a launch would be
// accepted and then lost. A launch that arrives from then on waits for this
// process to exit and starts normally. Before the first frame, this does
// nothing.
NIMVELLO_DESKTOP_EXPORT void NimvelloStartupEnd(void);

#ifdef __cplusplus
}
#endif

#endif  // NIMVELLO_DESKTOP_STARTUP_H_
