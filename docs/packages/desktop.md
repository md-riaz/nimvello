# nimvello_desktop

Desktop lifecycle for Nimvello apps — close-to-tray, single instance, protocol activation, auto-start, and suspend/resume as one event stream.

## When to use

Any Nimvello app that ships a desktop build (Windows, macOS, Linux) and needs at least one of:

- Close-to-tray (hide instead of quit)
- Single instance enforcement (forward second launch to the first)
- Protocol / deep-link activation
- Launch-at-login
- Sleep / wake awareness

## Architecture

```
┌──────────────────────────────────────┐
│      NimvelloDesktopCoordinator        │  ← all policy, zero native code
│  (implements NimvelloDesktopService)   │
├──────────┬──────────┬────────────────┤
│ WindowPort│ TrayPort │ AutoStartPort │
│ LinkPort  │PowerPort │SingleInstance │
└──────────┴──────────┴────────────────┘
      ▲                      ▲
 Real adapters          Fake (testing)
 (one per package)      (in-memory)
```

Each native capability has a **port interface** in `desktop_ports.dart`, implemented once over a real desktop package and once as an in-memory fake. The coordinator owns all policy:

- Close-to-tray when the tray icon is ready
- Tray activation / Show / Quit menu wiring
- Protocol link detection from secondary launch arguments
- Event deduplication within a configurable window
- Sleep/wake once-per-cycle reporting
- Cold-start event buffering until the first listener attaches
- Graceful degradation — a port that fails is listed in `capabilities.problems`

## Resolved packages

| Capability | Package | Version | Notes |
|---|---|---|---|
| Window | window_manager (nativeapi) | 0.7.1 | nativeapi-backed; legacy API deprecated |
| Windows caption colors | win32 | 6.4.0 | Applies DWM attributes to the nativeapi window |
| Tray | tray_manager (nativeapi) | 0.9.1 | Re-exports nativeapi TrayIcon |
| Auto-start | nativeapi `LaunchAtLogin` | 0.6.2 | Not `launch_at_startup` — see below |
| Deep links | app_links | 7.2.2 | |
| Single instance | windows_single_instance | 1.2.0 | Windows only |
| Sleep/wake | power_state_monitor | 0.1.2 | Windows only |
| Window storage | shared_preferences | 2.5.3 | Persists window bounds |

### Why not launch_at_startup?

`launch_at_startup ^0.5.1` depends on `win32 ^5.x`, but `flutter_secure_storage ^11.x` needs `win32 ^6.x`. The version ranges are incompatible. nativeapi already provides `LaunchAtLogin` with the same capability, and it ships `win32 ^6.x`.

## Event types

| Type | When | Key fields |
|---|---|---|
| `closeRequested` | User closes the window | `data['hidden']` — tray hide vs real close |
| `suspending` | System going to sleep | — |
| `resumed` | System woke up | — |
| `secondaryLaunch` | Another instance started | `arguments` |
| `protocolActivation` | App opened via URI scheme | `uri`, `id` |
| `notificationActivation` | App calls `reportNotificationActivation` when the user taps a notification | `id`, `data` |

## Configuration

```dart
NimvelloDesktopConfig(
  appId: 'com.example.myapp',       // stable across releases
  appName: 'My App',                // shown in auto-start entry
  tray: NimvelloTrayConfig(iconAsset: 'assets/tray.ico'),
  closeToTray: true,                // requires tray config
  singleInstance: true,
  protocolSchemes: {'myapp'},       // lower case, no ://
  autoStartArgument: '--autostart', // added to auto-start command
  deduplicationWindow: Duration(seconds: 2),
  titleBarStyle: NimvelloTitleBarStyle.customTitleBar,
  windowButtonVisibility: false,
  minimumSize: Size(640, 480),
  initialSize: Size(1024, 768),
  persistWindowBounds: true,
)
```

Both sizes default to `null`, leaving the platform defaults unchanged. When set, they apply after the window attaches; saved bounds are restored afterward and take precedence over `initialSize` unless `persistWindowBounds` is `false`. At runtime, call `NimvelloDesktop.service.setMinimumSize(size)` or `NimvelloDesktop.service.setSize(size)`, or `NimvelloDesktop.service.toggleCompactWindow(compactSize)` (with `NimvelloDesktop.service.isCompactWindow` to check the current state) to switch between normal bounds and a compact size. Custom window port and desktop service implementations must implement these methods.

The title bar defaults to `normal` and native window buttons default to visible. Non-default settings are applied after the window attaches. `hidden` removes the native title bar; `customTitleBar` places content under a transparent native title bar where supported. The native backend currently supports that overlay on macOS; unsupported platforms report the failure in `capabilities.problems['titleBarStyle']`. Hiding the title bar also hides its native buttons in the backend; call `setWindowButtonVisibility(true)` afterward if the platform supports showing them.

At runtime use `NimvelloDesktop.service.setTitleBarStyle(style)` and `NimvelloDesktop.service.setWindowButtonVisibility(visible)`. Native appearance and button visibility depend on the platform. Custom `NimvelloDesktopWindowPort` and `NimvelloDesktopService` implementations must implement both methods.

### Windows caption colors

Set `NimvelloDesktopConfig.titleBarTheme` to apply caption colors when the
window attaches. Pass a new palette to
`NimvelloDesktop.service.setTitleBarTheme(theme)` when your app changes theme.

```dart
const darkCaption = NimvelloTitleBarTheme(
  background: Color(0xFF202020),
  foreground: Color(0xFFF3F3F3),
  border: Color(0xFF424242),
);

await NimvelloDesktop.service.setTitleBarTheme(darkCaption);
```

Windows 11 (build 22000 or later) supports these colors on its native caption.
The OS still draws the caption and handles dragging, resizing, system buttons,
window scaling, and accessibility. Provide opaque, contrasting colors and
restore the system defaults when the app switches to a high-contrast theme.
An omitted color uses the system default, and `setTitleBarTheme(null)`
restores all three defaults. On Windows 10, other platforms, or when the
backend cannot apply a palette, check
`NimvelloDesktop.service.capabilities.problems['titleBarTheme']`.

An app that already renders a custom Flutter caption can use
`NimvelloTitleBarTheme` as its palette and apply the colors to its own widgets.
Windows native caption coloring is available with the `normal` title bar;
the existing `customTitleBar` overlay remains macOS-only. Custom window
ports implement `setTitleBarTheme` to support the native path, and custom
`NimvelloDesktopService` implementations expose `titleBarTheme` and
`titleBarListenable`.

#### Windows 10 caption color fallback

On Windows 10 (where `DWMWA_CAPTION_COLOR` is unsupported), apps can opt into a
reusable Flutter-rendered caption fallback by setting `titleBarFallback: true`
on `NimvelloDesktopConfig` and wrapping their root UI in `NimvelloTitleBarFrame`:

```dart
const desktopConfig = NimvelloDesktopConfig(
  appId: 'com.example.myapp',
  appName: 'My App',
  titleBarTheme: NimvelloTitleBarTheme(
    background: Color(0xFFF1F3F4),
    foreground: Color(0xFF202124),
    border: Color(0xFFE2E5E9),
  ),
  titleBarFallback: true,
);

// Inside MaterialApp.builder or around your root page:
NimvelloTitleBarFrame(
  title: const Text('My App'),
  child: child,
)
```

When native caption colors succeed (Windows 11), `NimvelloTitleBarFrame` renders
`child` directly with the native OS caption and reports
`NimvelloDesktopCapabilities.titleBarCaptionMode == NimvelloTitleBarCaptionMode.native`.
When native caption colors are unsupported (Windows 10) and `titleBarFallback`
is `true`, the coordinator hides the OS caption bar, activates the Flutter
caption fallback with dragging, edge resizing, double-click maximize/restore,
keyboard-accessible minimize/maximize/close buttons, and high-DPI scaling, and
reports `NimvelloTitleBarCaptionMode.flutterFallback`. When `titleBarFallback` is
`false` (the default), unsupported platforms keep the OS default caption
(`NimvelloTitleBarCaptionMode.system`) and report the error in
`capabilities.problems['titleBarTheme']`.

While the fallback is active, setting a non-hidden title bar style exits the
fallback and shows the requested native style. A later theme update can enable
the fallback again; clearing the theme restores the latest requested style.

## Plugin integration

Wire `NimvelloDesktopPlugin` into your app's boot sequence:

```dart
await Nimvello.boot(
  config: NimvelloConfig(
    // ... your config ...
    extensions: [
      NimvelloDesktopConfigExtension(
        NimvelloDesktopConfig(
          appId: 'com.example.myapp',
          appName: 'My App',
          tray: NimvelloTrayConfig(iconAsset: 'assets/tray.ico'),
          closeToTray: true,
          protocolSchemes: {'myapp'},
        ),
        windowsNotificationGuid: '{YOUR-GUID}',  // optional
        windowsAppUserModelId: 'com.example.myapp', // optional
      ),
    ],
  ),
  plugins: [const NimvelloDesktopPlugin()],
);
```

The plugin reads `NimvelloDesktopConfigExtension` from `NimvelloConfig.extensions`. Alternatively, pass config directly: `NimvelloDesktopPlugin(config: desktopConfig)`.

On non-desktop platforms an inert service is registered — `NimvelloDesktop` calls stay safe with no platform checks needed in app code.

## NimvelloDesktop facade

Static accessors for the registered desktop service:

```dart
// Access the full service
NimvelloDesktop.service

// Listen to desktop lifecycle events
NimvelloDesktop.events.listen((event) {
  if (event.type == NimvelloDesktopEventType.protocolActivation) {
    handleDeepLink(event.data['uri'] as String);
  }
});

// Query capabilities
if (NimvelloDesktop.capabilities.tray) { /* ... */ }

// Window control
await NimvelloDesktop.show();
await NimvelloDesktop.hide();
await NimvelloDesktop.quit();

// Dynamic tray updates (after setup)
await NimvelloDesktop.setTrayIcon('assets/new_icon.ico');
await NimvelloDesktop.setTrayTooltip('Syncing…');
await NimvelloDesktop.setTrayMenuItems([
  NimvelloTrayMenuItem(id: 'status', label: 'Online', enabled: false),
  NimvelloTrayMenuItem(
    id: 'mute',
    label: 'Mute notifications',
    checked: false,
    onTap: () => toggleMute(),
  ),
]);
```

## Tray menu items

Custom menu items sit between the built-in Show and Quit entries. Pass them in `NimvelloTrayConfig.customItems` for the initial menu, or call `setTrayMenuItems()` at any time to replace them:

```dart
NimvelloTrayConfig(
  iconAsset: 'assets/tray.ico',
  customItems: [
    NimvelloTrayMenuItem(id: 'pause', label: 'Pause', onTap: pause),
  ],
)
```

If the initial custom menu cannot be applied, startup continues and records
the error in `capabilities.problems['trayMenuItems']`.

Each `NimvelloTrayMenuItem` has:

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | `String` | required | Stable identifier |
| `label` | `String` | required | Display text |
| `onTap` | `void Function()?` | `null` | Click handler; `null` → inert |
| `enabled` | `bool` | `true` | Greyed out when `false` |
| `checked` | `bool?` | `null` | `null` → normal item; `true`/`false` → checkbox |

Throws `UnsupportedError` when tray is not available.

## Window persistence

The plugin automatically persists the window's position and size via `SharedPreferences` when `NimvelloDesktopConfig.persistWindowBounds` is `true` (the default). Bounds are saved on close and restored on the next launch.

When the backend reports display work areas, the coordinator keeps saved bounds
that fit and adjusts other bounds to the display with the most overlap. If the
old display is gone, it uses the nearest available work area. Position and size
use the same logical coordinates as the window, including negative monitor
origins and DPI-scaled sizes. The startup minimum is capped to the selected
area when the display is smaller than the configured minimum. Custom window
ports can implement `NimvelloDesktopDisplayPort` to provide work areas. With no
display data, valid saved coordinates are restored as supplied.

- **Storage key:** `velora_desktop.window_bounds`
- **Format:** JSON `{ "x": ..., "y": ..., "width": ..., "height": ... }`
- Corrupt or missing storage is handled gracefully — the configured initial size, or the OS default when unset, is used
- Bounds are saved only on a real close or quit, not when hiding to tray
- If the app quits while in compact mode (`isCompactWindow == true`), the captured normal bounds are saved rather than the temporary compact size
- Set `persistWindowBounds: false` to disable restoring and saving bounds

Custom setups can pass any `NimvelloDesktopStoragePort` implementation to the coordinator, or omit the `storage` parameter to disable persistence.

## Protocol / deep-link registration

`NimvelloDesktopConfig.protocolSchemes` tells the coordinator which URI schemes to watch for, but the OS must know about them too. Registration is per-platform:

| Platform | Where | Example for `myapp://` |
|---|---|---|
| **Windows** | HKCU registry via the app's MSIX manifest or an installer script | `<Protocol Name="myapp" />` in `Package.appxmanifest`, or `HKCU\Software\Classes\myapp\shell\open\command` → `"C:\...\app.exe" "%1"` |
| **macOS** | `Info.plist` under `CFBundleURLTypes` | `<key>CFBundleURLSchemes</key><array><string>myapp</string></array>` |
| **Linux** | `.desktop` file `MimeType` field | `MimeType=x-scheme-handler/myapp;` and `xdg-mime default myapp.desktop x-scheme-handler/myapp` |

The `app_links` package handles incoming URIs once the scheme is registered. Cold-start links are delivered as the first event; links received while running arrive on the stream. Both are de-duplicated within the configured `deduplicationWindow`.

Treat every activation URI as untrusted input. Your app owns mobile link
registration and parsing for its own schemes. Validate the scheme, route, and
parameters against what your app supports, and handle parser failures by
discarding the link. Ask the user to confirm before taking a sensitive action
such as replacing the signed-in account.

## Notification activation

When the user taps a desktop notification, report the activation so it joins the same ordered, de-duplicated event stream as protocol activations and secondary launches:

```dart
// From anywhere in the app:
NimvelloDesktop.reportNotificationActivation(
  id: notification.id,          // unique per tap, not per notification
  data: notification.payload,   // passed through to listeners
);

// Listen alongside other desktop events:
NimvelloDesktop.events.listen((event) {
  if (event.type == NimvelloDesktopEventType.notificationActivation) {
    final payload = event.data; // the map you passed above
    navigateTo(payload);
  }
});
```

The bridge between your notification package (`nimvello_fcm`, `flutter_local_notifications`, or the system API) and the desktop event stream is a single `reportNotificationActivation` call in your notification handler. This keeps the desktop package free of notification-library dependencies.

**De-duplication**: the `id` parameter is the de-duplication key — a repeat tap on the same notification within `deduplicationWindow` is reported once. Use a unique id per *activation* (not per notification) if a second tap on the same notification should be reported again.

## Sleep / wake events

The coordinator reports `suspending` before the system sleeps and `resumed` after it wakes, once per cycle:

```dart
NimvelloDesktop.events.listen((event) {
  switch (event.type) {
    case NimvelloDesktopEventType.suspending:
      pauseBackgroundSync();
    case NimvelloDesktopEventType.resumed:
      resumeBackgroundSync();
    default:
      break;
  }
});
```

### Platform support

| Platform | Status | Package |
|---|---|---|
| **Windows** | Supported | `power_state_monitor` — listens for `WM_POWERBROADCAST` |
| **macOS** | Not yet supported | Needs `NSWorkspace` `willSleepNotification` / `didWakeNotification` |
| **Linux** | Not yet supported | Needs D-Bus `org.freedesktop.login1.Manager` `PrepareForSleep` |

On unsupported platforms the capability degrades gracefully: `capabilities.powerEvents` is `false` and no events are emitted. The `problems` map says why.

## Foreground detection, clipboard-preserving paste, text injection, and secure-field guard

`nimvello_desktop` also provides cross-platform OS input ports under `lib/src/input/` with Windows Win32/UIA and macOS AppKit/`CGEvent`/`AXUIElement` adapters, plus in-memory fakes for testing:

| Port | Purpose | Windows backend | macOS backend |
|---|---|---|---|
| `ForegroundAppPort` | `isAppForeground()`, `captureTarget()` (`ForegroundTarget`) | `GetForegroundWindow` / `GetWindowThreadProcessId` / `QueryFullProcessImageName` | `NSWorkspace.sharedWorkspace.frontmostApplication` (+ `AXUIElement` title) |
| `ClipboardPastePort` | `snapshot()`, `writeText()`, `restore()` | `OpenClipboard` / `EnumClipboardFormats` / `GetClipboardSequenceNumber` | `NSPasteboard.generalPasteboard` / `changeCount` |
| `TextInjectionPort` | `waitForModifiersRelease()`, `sendPasteShortcut()`, `typeText()` | `GetAsyncKeyState` / `SendInput` (`Ctrl+V` & `KEYEVENTF_UNICODE`) | `CGEventSourceFlagsState` / `CGEventPost` (`Cmd+V` & `CGEventKeyboardSetUnicodeString`) |
| `SecureFieldGuardPort` | `checkFocusedField()` (`SecureFieldCheck`) | `IUIAutomation` (`UIA_IsPasswordPropertyId`) + `ES_PASSWORD` / `EM_GETPASSWORDCHAR` | `AXUIElement` (`kAXSecureTextFieldSubrole`) |

Use `TextInjector` (also exposed via `NimvelloDesktop.textInjector` and `NimvelloDesktopService.textInjector`) to coordinate clipboard-preserving paste and Unicode typing with the secure-field guard:

```dart
final target = await NimvelloDesktop.captureForegroundTarget();
if (await NimvelloDesktop.isSecureFieldFocused()) {
  // Refuse to inject into a password field.
  return;
}

final result = await NimvelloDesktop.pastePreservingClipboard(
  'Inserted text',
  blockSecureField: true,
);
if (result.succeeded) {
  // Clipboard contents were restored in result.clipboardRestored.
}
```

On macOS, `AXUIElement` inspection and synthetic `CGEventPost` injection require Accessibility permission (`AXIsProcessTrusted`); when not granted, `checkFocusedField()` returns `SecureFieldStatus.unavailable`. On Linux and non-desktop platforms, these ports degrade gracefully and report `false` in `NimvelloDesktopCapabilities` (`foregroundDetection`, `clipboardPaste`, `textInjection`, `secureFieldGuard`).

## Testing

Import `package:nimvello_desktop/nimvello_desktop.dart` — the barrel exports `testing.dart` with in-memory fakes of every port:

- `FakeWindowPort` — tracks show/hide/close/bounds, minimum size, size, title bar style and colors, and button visibility
- `FakeTrayPort` — exposes `onActivate`/`onShow`/`onQuit` triggers; tracks `iconAsset`, `tooltip`, `menuItems`
- `FakeAutoStartPort` — in-memory enabled flag
- `FakeSingleInstancePort` — controllable claim success
- `FakeLinkPort` — settable initial link and stream
- `FakePowerPort` — emits power signals on demand
- `FakeDesktopStoragePort` — `Map<String, String>` backed storage
- `FakeForegroundAppPort` — controllable foreground status and `ForegroundTarget`
- `FakeClipboardPastePort` — in-memory multi-format snapshot/restore with external-write simulation
- `FakeTextInjectionPort` — records modifier waits, paste shortcuts, and Unicode typing in order
- `FakeSecureFieldGuardPort` — controllable `SecureFieldStatus` (`standard`, `secure`, `unavailable`)

The coordinator is fully testable without native dependencies or a desktop environment.
