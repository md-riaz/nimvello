# nimvello_desktop

Desktop lifecycle for Nimvello apps: close-to-tray, single instance, protocol activation, auto-start, global hotkeys, and suspend/resume as one event stream.

## Overview

`nimvello_desktop` wraps desktop platform capabilities behind port interfaces so the coordinator (all policy, zero native code) is testable in-memory, and the app gets one `Stream<DesktopEvent>` for everything:

| Capability | Package | Port |
|---|---|---|
| Window close interception, show/hide, Dock policy | nativeapi 0.6.x (via window_manager 0.7) | `WindowPort` |
| Always on top | nativeapi 0.6.x | `AlwaysOnTopPort` |
| Tray icon (including macOS templates) and context menu | nativeapi 0.6.x (via tray_manager 0.9) | `TrayPort` |
| Launch at login | nativeapi 0.6.x (`LaunchAtLogin`) | `AutoStartPort` |
| Single instance | The Windows runner, or `windows_single_instance` 1.2 without its support; `nativeapi` 0.6.x + macOS reopen plugin (macOS) | `SingleInstancePort` |
| Window at the first frame (Windows runner) | own native plugin | `StartupPort` |
| Protocol / deep links | app_links 7.2 | `LinkPort` |
| Sleep / wake | Own Windows plugin (`WM_POWERBROADCAST`), Windows only | `PowerPort` |
| Global hotkeys | win32 6.4 (`RegisterHotKey` + `WH_KEYBOARD_LL`) | `HotkeyPort` |
| OS permissions (mic, accessibility, input) | Win32 / macOS FFI | `OsPermissions` |
| Foreground window / app | Win32 / AppKit FFI | `ForegroundAppPort` |
| Clipboard snapshot / restore | Win32 / AppKit FFI | `ClipboardPastePort` |
| Paste shortcut & Unicode typing | Win32 `SendInput` / macOS `CGEvent` FFI | `TextInjectionPort` |
| Password / secure-field guard | Win32 `IUIAutomation` / macOS `AXUIElement` FFI | `SecureFieldGuardPort` |
| Floating overlay / HUD | nativeapi + win32 | `OverlayHudPort` |

## Usage

```dart
import 'package:nimvello_desktop/nimvello_desktop.dart';

final desktop = DesktopCoordinator(
  config: DesktopConfig(
    appId: 'com.example.myapp',
    appName: 'My App',
    tray: TrayConfig(iconAsset: 'assets/tray.ico'),
    closeToTray: true,
    singleInstance: true,
    protocolSchemes: {'myapp'},
  ),
  window: WindowManagerAdapter(),
  tray: TrayManagerAdapter(),
  autoStart: NativeApiAutoStartAdapter(),
  singleInstance: SingleInstanceAdapter(),
  links: AppLinksAdapter(),
  power: PowerStateMonitorAdapter(),
  hotkeys: WindowsHotkeyAdapter(),
  overlay: OverlayHudAdapter(),
);

await desktop.initialize();
desktop.events.listen((event) {
  switch (event.type) {
    case DesktopEventType.closeRequested:
      // event.data['hidden'] == true when hidden to tray
    case DesktopEventType.protocolActivation:
      // event.uri holds the deep link
    case DesktopEventType.secondaryLaunch:
      // event.arguments holds the command line
    case DesktopEventType.suspending:
    case DesktopEventType.resumed:
      // lifecycle
    case DesktopEventType.notificationActivation:
      // event.id and event.data identify the notification
    case DesktopEventType.hotkeyTriggered:
    case DesktopEventType.hotkeyPressed:
    case DesktopEventType.hotkeyReleased:
      // event.id identifies the global hotkey
    case DesktopEventType.sessionEnding:
      // Windows is ending the session; data['intent'] says why
  }
});
```

## Always on top

`setAlwaysOnTop(true)` pins the window and saves the choice; `alwaysOnTop` is the
state. `AlwaysOnTopButton` is the control for a title bar, and
`TitleBarFrame(showAlwaysOnTopButton: true)` adds it to the fallback caption bar.
The constructor above saves nothing until you pass `storage:`. See
[Always on top](../../docs/packages/desktop.md#always-on-top).

## Testing

Use the in-memory fakes from `package:nimvello_desktop/nimvello_desktop.dart` (`FakeOsPermissions` is in `package:nimvello_desktop/testing.dart`):

```dart
import 'package:nimvello_desktop/nimvello_desktop.dart';

final window = FakeWindowPort();
final tray = FakeTrayPort();
// ... wire into DesktopCoordinator
```

## Design decisions

- **nativeapi over launch_at_startup**: `launch_at_startup ^0.5.1` requires `win32 ^5.x` which conflicts with `flutter_secure_storage ^11.x` (`win32 ^6.x`). nativeapi's `LaunchAtLogin` provides the same capability without the conflict.
- **Port architecture**: each native capability has an interface, implemented once over a real package and once as a fake, so the coordinator is testable without native dependencies.
- **Graceful degradation**: a port that fails during `initialize()` is listed in `capabilities.problems`; the rest keeps working.
