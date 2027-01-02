# nimvello_desktop

Desktop lifecycle for Nimvello apps — close-to-tray, single instance, protocol activation, auto-start, global hotkeys, and suspend/resume as one event stream.

## When to use

Any Nimvello app that ships a desktop build (Windows, macOS, Linux) and needs at least one of:

- Close-to-tray (hide instead of quit)
- Single instance enforcement (forward second launch to the first)
- Protocol / deep-link activation
- Launch-at-login
- Global hotkeys (toggle/trigger and push-to-talk press/release)
- Sleep / wake awareness

## Build a Nimvello app for desktop

An app doesn't need `nimvello_desktop` to run on desktop. It needs the platform folders:

```sh
nimvello new my_app --platforms=android,ios,web,windows,macos,linux   # a new app
flutter create --platforms=windows,macos,linux .                      # an existing app
```

Without `--platforms`, `nimvello new` makes the Android, iOS, and web folders only.

| | Windows | macOS | Linux |
|---|---|---|---|
| CI builds an app from `nimvello new` | Yes | Yes | Yes |
| CI starts a built app | Yes, `examples/desktop_readiness` | No | No |
| Token storage | Works as is | Needs [Keychain access](#macos) | Needs `libsecret` and a keyring |
| `nimvello_db`, `nimvello_offline` | Yes | Yes | Yes |
| `nimvello_local_notifications` | Yes, with [your app's GUID](local-notifications.md#platforms) | Yes | Shows, but can't schedule |
| `nimvello_fcm` | No | Yes, not checked in CI | No |
| `nimvello_desktop` | Yes | No global hotkeys, sleep events, or caption colors | Also no single instance |

CI runs the Dart tests of most packages on Linux only, without a window.

### macOS

A macOS app runs in a sandbox, so it needs permission for each of these:

- **Network:** `nimvello new` adds it. In an existing app, add `com.apple.security.network.client` to `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`.
- **Keychain:** without access, a login isn't remembered. In Xcode, choose your Apple team and add **Keychain Sharing** under **Signing & Capabilities**.
- **Files the user picks:** `nimvello_media` needs `com.apple.security.files.user-selected.read-only` in the same two files.

To work without an Apple team, store the token in the login keychain instead. Add `flutter_secure_storage` to your app and pass the storage at boot:

```dart
await Nimvello.boot(
  config: config,
  storage: await StorageService.initialize(
    secureStorage: const FlutterSecureStorage(
      mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    ),
  ),
);
```

### Linux and Windows

To build on Linux, install Flutter's Linux packages and `libsecret-1-dev`; `nimvello doctor` reports what it doesn't find. Users need `libsecret-1-0` and a keyring such as GNOME Keyring. Without a keyring the app starts, but [nobody can stay signed in](../auth.md#when-secure-storage-is-unavailable). To build on Windows, install the **C++ ATL** component of Visual Studio.

Flutter's Linux engine exports part of its own unwinder, which makes the app abort where a plugin catches a C++ exception, as secure storage does without a keyring ([flutter#196402](https://github.com/flutter/flutter/issues/196402)). `nimvello new` adds the fix to `linux/runner/CMakeLists.txt`. In an existing app, or after `flutter create --platforms=linux`, add it above `target_link_libraries`; `nimvello doctor` reports when it is missing:

```cmake
target_link_options(${BINARY_NAME} PRIVATE
  "LINKER:--push-state,--no-as-needed,-lgcc_s,--pop-state")
```

A plain `-lgcc_s` is not enough: a linker that defaults to `--as-needed` drops it.

## Architecture

```
┌──────────────────────────────────────┐
│      DesktopCoordinator        │  ← all policy, zero native code
│  (implements DesktopService)   │
├──────────┬──────────┬────────────────┤
│ WindowPort│ TrayPort │ AutoStartPort │
│ LinkPort  │PowerPort │SingleInstance │
│ HotkeyPort│OverlayHud │ StoragePort    │
└──────────┴──────────┴────────────────┘
      ▲                      ▲
 Real adapters          Fake (testing)
 (one per package)      (in-memory)
```

Each native capability has a **port interface** in `ports.dart`, implemented once over a real desktop package and once as an in-memory fake. The Dart side owns all policy:

- Close-to-tray when the tray icon is ready
- Tray activation / Show / Quit menu wiring
- Protocol link detection from secondary launch arguments
- Event deduplication within a configurable window
- Sleep/wake once-per-cycle reporting
- Cold-start event buffering until the first listener attaches
- Graceful degradation — a port that fails is listed in `capabilities.problems`

Inside the package, each piece of state belongs to one controller under `lib/src/controllers/`: window and title bar, tray, session (ledger, sleep, session end), hotkeys, activations, overlay and auto-start. Controllers see each other only through small interfaces. `DesktopCoordinator` composes them and orders startup, quitting, close requests and teardown.

## Startup order

Before the first frame the plugin claims the single instance, sets the window up and applies a [hidden start](../performance.md#two-stages), which needs the tray. Without a hidden start the tray, hotkeys, protocol links, auto-start, power events and the overlay are set up after the first frame, so their `capabilities` are `false` until `Nimvello.ready`. A call that needs one of them, such as `setTrayTooltip` or `registerHotkey`, waits for the setup. With `closeToTray`, a close before the tray is ready waits for it, then hides the window, or quits if the tray failed.

## Resolved packages

| Capability | Package | Version | Notes |
|---|---|---|---|
| Window | window_manager (nativeapi) | 0.7.2 | nativeapi-backed; legacy API deprecated |
| Windows caption colors | win32 | 6.4.0 | Applies DWM attributes to the nativeapi window |
| Tray | tray_manager (nativeapi) | 0.9.2 | Re-exports nativeapi TrayIcon |
| Auto-start | nativeapi `LaunchAtLogin` | 0.6.3 | Not `launch_at_startup` — see below |
| Deep links | app_links | 7.2.2 | |
| Single instance | The Windows runner, or `windows_single_instance` without [its support](#windows-startup); `nativeapi` + macOS reopen plugin (macOS) | 1.2.0 / 0.6.3 | `SingleInstanceAdapter` selects per OS |
| Sleep/wake | The package's own Windows plugin (`WM_POWERBROADCAST`) | — | Windows only |
| Global hotkeys | win32 (`RegisterHotKey` + `WH_KEYBOARD_LL`) | 6.4.0 | Windows only |
| Window storage | shared_preferences | 2.5.6 | Persists window bounds |
| Session ledger | path_provider | 2.1.x | Locates the file for the session record |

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
| `hotkeyTriggered` | A `trigger` global hotkey was activated | `id`, `data['shortcut']` |
| `hotkeyPressed` | A `hold` (push-to-talk) global hotkey was pressed | `id`, `data['shortcut']` |
| `hotkeyReleased` | A `hold` global hotkey was released or cancelled (`data['cancelled']`) | `id`, `data['shortcut']` |

## Configuration

```dart
DesktopConfig(
  appId: 'com.example.myapp',       // stable across releases
  appName: 'My App',                // shown in auto-start entry
  tray: TrayConfig(
    iconAsset: 'assets/tray.ico',
    isTemplate: true,               // monochrome template image on macOS
  ),
  closeToTray: true,                // requires tray config
  startHidden: false,               // true starts hidden in tray
  hideDockIconWhenHidden: true,     // macOS accessory policy while hidden
  singleInstance: true,
  protocolSchemes: {'myapp'},       // lower case, no ://
  autoStartArgument: '--autostart', // added to auto-start command
  deduplicationWindow: Duration(seconds: 2),
  titleBarStyle: TitleBarStyle.customTitleBar,
  windowButtonVisibility: false,
  minimumSize: Size(640, 480),
  initialSize: Size(1024, 768),
  persistWindowBounds: true,
  hotkeys: [
    HotkeyDefinition(
      id: 'ptt',
      shortcut: HotkeyShortcut(
        key: HotkeyKey.space,
        modifiers: {HotkeyModifier.control, HotkeyModifier.shift},
      ),
      mode: HotkeyMode.hold,
    ),
  ],
)
```

Both sizes default to `null`, leaving the platform defaults unchanged. When set, they apply after the window attaches; saved bounds are restored afterward and take precedence over `initialSize` unless `persistWindowBounds` is `false`. At runtime, call `NimvelloDesktop.service.setMinimumSize(size)` or `NimvelloDesktop.service.setSize(size)`, or `NimvelloDesktop.service.toggleCompactWindow(compactSize)` (with `NimvelloDesktop.service.isCompactWindow` to check the current state) to switch between normal bounds and a compact size. Custom window port and desktop service implementations must implement these methods.

The title bar defaults to `normal` and native window buttons default to visible. Non-default settings are applied after the window attaches. `hidden` removes the native title bar; `customTitleBar` places content under a transparent native title bar where supported. The native backend currently supports that overlay on macOS; unsupported platforms report the failure in `capabilities.problems['titleBarStyle']`. Hiding the title bar also hides its native buttons in the backend; call `setWindowButtonVisibility(true)` afterward if the platform supports showing them.

At runtime use `NimvelloDesktop.service.setTitleBarStyle(style)` and `NimvelloDesktop.service.setWindowButtonVisibility(visible)`. Native appearance and button visibility depend on the platform. Custom `WindowPort` and `DesktopService` implementations must implement both methods, and custom `WindowPort` implementations must accept `{bool skipTaskbar = false}` on `hide`.

Set `startHidden: true` to launch directly into the system tray without showing the main window or taskbar entry until `show()` is called (via tray activation, the Show menu item, or a secondary launch). It takes effect only when a tray icon is configured and ready; otherwise the window remains visible.

### Windows caption colors

Set `DesktopConfig.titleBarTheme` to apply caption colors when the
window attaches. Pass a new palette to
`NimvelloDesktop.service.setTitleBarTheme(theme)` when your app changes theme.

```dart
const darkCaption = TitleBarTheme(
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
`TitleBarTheme` as its palette and apply the colors to its own widgets.
Windows native caption coloring is available with the `normal` title bar;
the existing `customTitleBar` overlay remains macOS-only. Custom window
ports implement `setTitleBarTheme` to support the native path, and custom
`DesktopService` implementations expose `titleBarTheme` and
`titleBarListenable`.

#### Windows 10 caption color fallback

On Windows 10 (where `DWMWA_CAPTION_COLOR` is unsupported), apps can opt into a
reusable Flutter-rendered caption fallback by setting `titleBarFallback: true`
on `DesktopConfig` and wrapping their root UI in `TitleBarFrame`:

```dart
const desktopConfig = DesktopConfig(
  appId: 'com.example.myapp',
  appName: 'My App',
  titleBarTheme: TitleBarTheme(
    background: Color(0xFFF1F3F4),
    foreground: Color(0xFF202124),
    border: Color(0xFFE2E5E9),
  ),
  titleBarFallback: true,
);

// Inside MaterialApp.builder or around your root page:
TitleBarFrame(
  title: const Text('My App'),
  child: child,
)
```

When native caption colors succeed (Windows 11), `TitleBarFrame` renders
`child` directly with the native OS caption and reports
`DesktopCapabilities.titleBarCaptionMode == TitleBarCaptionMode.native`.
When native caption colors are unsupported (Windows 10) and `titleBarFallback`
is `true`, the coordinator hides the OS caption bar, activates the Flutter
caption fallback with dragging, edge resizing, double-click maximize/restore,
keyboard-accessible minimize/maximize/close buttons, and high-DPI scaling, and
reports `TitleBarCaptionMode.flutterFallback`. When `titleBarFallback` is
`false` (the default), unsupported platforms keep the OS default caption
(`TitleBarCaptionMode.system`) and report the error in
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
      DesktopConfigExtension(
        DesktopConfig(
          appId: 'com.example.myapp',
          appName: 'My App',
          tray: TrayConfig(iconAsset: 'assets/tray.ico'),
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

The plugin reads `DesktopConfigExtension` from `NimvelloConfig.extensions`. Alternatively, pass config directly: `NimvelloDesktopPlugin(config: desktopConfig)`.

On non-desktop platforms an inert service is registered — `NimvelloDesktop` calls stay safe with no platform checks needed in app code.

## NimvelloDesktop facade

Static accessors for the registered desktop service and OS permissions:

```dart
// Access the full service
NimvelloDesktop.service

// Check, request, and deep-link desktop OS permissions
final status = await NimvelloDesktop.osPermissions.check(
  OsPermission.microphone,
);
if (!status.isGranted) {
  await NimvelloDesktop.osPermissions.requestOrOpenSettings(
    OsPermission.microphone,
  );
}

// Listen to desktop lifecycle events
NimvelloDesktop.events.listen((event) {
  if (event.type == DesktopEventType.protocolActivation) {
    handleDeepLink(event.data['uri'] as String);
  }
});

// Query capabilities
if (NimvelloDesktop.capabilities.tray) { /* ... */ }

// Window control
await NimvelloDesktop.show();
await NimvelloDesktop.hide();
await NimvelloDesktop.setDockIconVisible(false); // macOS accessory policy; no-op elsewhere
await NimvelloDesktop.quit();

// Dynamic tray updates (after setup)
await NimvelloDesktop.setTrayIcon('assets/new_icon.png', isTemplate: true);
await NimvelloDesktop.setTrayTooltip('Syncing…');
await NimvelloDesktop.setTrayMenuItems([
  TrayMenuItem(id: 'status', label: 'Online', enabled: false),
  TrayMenuItem(
    id: 'mute',
    label: 'Mute notifications',
    checked: false,
    onTap: () => toggleMute(),
  ),
]);
```

### macOS Dock icon & template tray icons

- **Dock icon / activation policy**: Call `NimvelloDesktop.setDockIconVisible(false)` (or `NimvelloDesktop.service.setDockIconVisible(false)`) to switch a macOS app to `NSApplicationActivationPolicyAccessory` (hiding the Dock icon for menu-bar-first apps), and `setDockIconVisible(true)` to restore `NSApplicationActivationPolicyRegular`. Set `hideDockIconWhenHidden: true` on `DesktopConfig` to switch automatically on `hide()` / `show()`. On Windows and Linux, `setDockIconVisible` is a safe no-op. Custom `WindowPort` and `DesktopService` implementations must implement `setDockIconVisible(bool visible)`.
- **Template tray icons**: Set `isTemplate: true` on `TrayConfig` (or pass `isTemplate:` to `setTrayIcon(...)`) so macOS adapts monochrome menu bar icons automatically between light and dark menu bars. Omitting `isTemplate` on `setTrayIcon` preserves the existing template setting.
- **Single instance on macOS**: `SingleInstanceAdapter` (wired automatically by `NimvelloDesktopPlugin`) uses `MacosSingleInstanceAdapter` on macOS (`nativeapi`'s POSIX single-instance lock + Unix socket for secondary launch arguments, plus the macOS plugin's `NSRunningApplication` activation and `kAEReopenApplication` reopen forwarding) and `WindowsSingleInstanceAdapter` on Windows. See [Windows startup](#windows-startup).

## Tray menu items

Custom menu items sit between the built-in Show and Quit entries. Pass them in `TrayConfig.customItems` for the initial menu, or call `setTrayMenuItems()` at any time to replace them:

```dart
TrayConfig(
  iconAsset: 'assets/tray.ico',
  customItems: [
    TrayMenuItem(id: 'pause', label: 'Pause', onTap: pause),
  ],
)
```

If the initial custom menu cannot be applied, startup continues and records
the error in `capabilities.problems['trayMenuItems']`.

Each `TrayMenuItem` has:

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | `String` | required | Stable identifier |
| `label` | `String` | required | Display text |
| `onTap` | `void Function()?` | `null` | Click handler; `null` → inert |
| `enabled` | `bool` | `true` | Greyed out when `false` |
| `checked` | `bool?` | `null` | `null` → normal item; `true`/`false` → checkbox |

Throws `UnsupportedError` when tray is not available.

## Window persistence

The plugin automatically persists the window's position and size via `SharedPreferences` when `DesktopConfig.persistWindowBounds` is `true` (the default). Bounds are saved on close and restored on the next launch.

When the backend reports display work areas, the coordinator keeps saved bounds
that fit and adjusts other bounds to the display with the most overlap. If the
old display is gone, it uses the nearest available work area. Position and size
use the same logical coordinates as the window, including negative monitor
origins and DPI-scaled sizes. The startup minimum is capped to the selected
area when the display is smaller than the configured minimum. Custom window
ports can implement `DisplayPort` to provide work areas. With no
display data, valid saved coordinates are restored as supplied.

- **Storage key:** `velora_desktop.window_bounds`
- **Format:** JSON `{ "x": ..., "y": ..., "width": ..., "height": ... }`
- Corrupt or missing storage is handled gracefully — the configured initial size, or the OS default when unset, is used
- Bounds are saved when hiding to tray as well as on a real close or quit; minimized or invalid sentinel coordinates are ignored
- If the app quits while in compact mode (`isCompactWindow == true`), the captured normal bounds are saved rather than the temporary compact size
- Set `persistWindowBounds: false` to disable restoring and saving bounds

Custom setups can pass any `DesktopStoragePort` implementation to the coordinator, or omit the `storage` parameter to disable persistence.

## Always on top

The user can pin the window above other windows. `alwaysOnTop` is a
`ValueListenable<bool>` with the state, and `setAlwaysOnTop` changes it:

```dart
if (NimvelloDesktop.capabilities.alwaysOnTop) {
  await NimvelloDesktop.setAlwaysOnTop(!NimvelloDesktop.alwaysOnTop.value);
}
```

`setAlwaysOnTop` throws `UnsupportedError` where the capability is `false`, and
when the platform ignores the change. The state and the saved choice then stay
as they were.

The choice is saved through `DesktopStoragePort` under
`nimvello_desktop.always_on_top`, whatever `persistWindowBounds` says, and
`initialize()` reapplies a saved pin before the first frame. A choice that can't
be restored or saved is listed in `capabilities.problems['alwaysOnTop']`.

Put `AlwaysOnTopButton` in your own title bar, or set
`showAlwaysOnTopButton: true` on `TitleBarFrame` to have it left of Minimize.
The frame draws a title bar only in
[the Windows 10 caption fallback](#windows-10-caption-color-fallback), so where
the system draws the title bar, as on Windows 11, use the button in your own UI.
The button shows the state, reports it to assistive technology as a toggle, needs
no `Overlay`, and renders nothing where pinning is unsupported.

| Platform | Behavior |
|---|---|
| Windows | Topmost window. It is pinned again if other code unpins it, such as `windows_single_instance` when a second launch brings the window forward |
| macOS | Floating window level, suspended while the window is full screen |
| Linux, X11 | A request to the window manager, which may ignore it. An unpin from the window manager's menu sets `alwaysOnTop` to `false` and is saved |
| Linux, Wayland | Unsupported |
| Other platforms | Unsupported |

The window stays pinned through `show`, `hide`, compact mode and hiding to the
tray. A dialog opens above a pinned window only if the app window owns it. On
Windows a file dialog of [`nimvello_media`](media.md) is owned by the window in
front when it opens, which is the app window after a click in the app. On Linux
its file dialog has no owner, so it can open behind a pinned window.

A custom `WindowPort` supports pinning by implementing `AlwaysOnTopPort`, and
calls `onAlwaysOnTopLost` when the user unpins the window outside the app.
Custom `DesktopService` implementations implement `alwaysOnTop` and
`setAlwaysOnTop`.

## Windows startup

By default, a Flutter app on Windows shows nothing until its first frame, and a second launch starts a whole engine before Dart finds out that the app is already running. Four calls in your runner change that:

- A second launch hands its arguments to the running app and exits, with no engine and no window.
- A small native window says that the app is starting until the first frame is ready. It has a taskbar button, so the user does not click the icon again. If they do, it comes forward and its taskbar button flashes.
- The main window shows at the first frame your app draws, with content in it.
- A launch at login (`autoStartArgument`) shows no window at all. An app with `startHidden` doesn't either, when the runner sets `start_hidden` too.
- After 20 seconds, or when your app reports a failure, the startup window offers **Try again** and **Exit**.

Without these calls everything else in this page still works, and `singleInstance` uses `windows_single_instance`.

### Change your runner

In `windows/runner/main.cpp`, decide first which process owns the app:

```cpp
#include <nimvello_desktop/startup.h>

#include "resource.h"

int APIENTRY wWinMain(/* … */) {
  // First, so that a second launch ends here, before COM and the engine.
  NimvelloStartupOptions startup{};
  startup.app_id = L"com.example.myapp";
  startup.app_name = L"My App";
  startup.icon_resource = IDI_APP_ICON;
  switch (NimvelloStartupBegin(&startup)) {
    case kNimvelloStartupPrimary:
      break;
    case kNimvelloStartupForwarded:
      return EXIT_SUCCESS;
    case kNimvelloStartupForwardFailed:
      return EXIT_FAILURE;
  }

  // … the code that was here, with one addition:

  if (!window.Create(L"My App", origin, size)) {
    NimvelloStartupFailed();
    return EXIT_FAILURE;
  }
```

In `windows/runner/flutter_window.cpp`, let the first frame decide whether to show the window, and stop taking launches before the engine shuts down:

```cpp
#include <nimvello_desktop/startup.h>

flutter_controller_->engine()->SetNextFrameCallback([&]() {
  NimvelloStartupFirstFrame(this->GetHandle());  // was: this->Show();
});

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    // A launch from here on waits for this process and starts the app again.
    NimvelloStartupEnd();
    flutter_controller_ = nullptr;
  }
  // … the code that was here …
}
```

`app_id` must be the same as `DesktopConfig.appId`. If it differs, your app does not receive the arguments of a second launch. Set `auto_start_argument` too if you changed `DesktopConfig.autoStartArgument`. The runner decides alone, so it also allows only one process when `singleInstance` is `false`. If your app should run more than once, don't make these calls.

[`examples/desktop_readiness`](../../examples/desktop_readiness/) has the complete runner, with arguments that simulate a slow and a failed start.

### Say what is happening

`DesktopStartup` works before `Nimvello.boot`:

```dart
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  const startup = DesktopStartup();
  try {
    await startup.setStage(StartupStage.loadingData);
    await Nimvello.boot(config: config, plugins: plugins);
  } on Object {
    await startup.reportFailure();
    rethrow;
  }
  runApp(const MyApp());
}
```

The stages are `starting`, `loadingData`, `restoringSession`, and `almostReady`. There is no way to pass your own text from Dart, so that no name or file title can show before the user is known. If your app can draw its own error page, call `runApp` with it instead of `reportFailure`. The startup window closes at any first frame. On other platforms these calls do nothing.

### Change the window

| Option | Default | Purpose |
|---|---|---|
| `texts` | English | One text for each `NimvelloStartupText`. Set these to translate the window |
| `icon_resource` | none | Icon from `Runner.rc` |
| `startup_window_delay_ms` | 50 | Wait before the window appears. Raise it if your app starts fast and you would rather show nothing than a short window |
| `start_hidden` | `FALSE` | Set it to `TRUE` together with `DesktopConfig.startHidden`. Otherwise the startup window shows until Dart has read your configuration |
| `slow_start_ms` | 20000 | When to offer **Try again** and **Exit** |
| `disable_startup_window` | `FALSE` | No window while the app starts normally. It still shows when the start is slow or fails, or nobody could end the process |

The window uses system fonts and colors, so it follows high-contrast themes. Its texts are ordinary labels that a screen reader can read. A change of the status text is reported to the system, but not every screen reader speaks it unasked. Its size and layout are fixed.

### Limits

- A second launch with `autoStartArgument`, from a second login entry, is ignored: it opens no window and raises no event.
- One process owns the app for each signed-in Windows session, not for each PC.
- When the running app was started as administrator and the second launch was not, Windows keeps them apart. The second process then exits with `EXIT_FAILURE` and shows nothing.
- **Try again** and **Exit** end the process at once, because it may not respond. Your app gets no chance to save.
- `reportFailure` and the slow state do not show in a launch at login, because no window does.

## Session ledger

Turn on `sessionLedger` to learn at startup how the previous session ended:

```dart
DesktopConfig(
  appId: 'com.example.myapp',
  appName: 'My App',
  sessionLedger: true, // needs singleInstance, which is on by default
)
```

Read the answer after boot:

```dart
final previous = NimvelloDesktop.previousSession;
if (previous.outcome == PreviousSessionOutcome.ungracefulUnknown) {
  breadcrumbs.add(
    'previous session ended without a recorded exit',
    data: {'lastState': previous.lastState?.name},
  );
}
```

| `outcome` | Meaning |
|---|---|
| `none` | No earlier session is on record, the ledger is off, or its file could not be read. In the last case `capabilities.problems['sessionLedger']` says so |
| `graceful` | The app recorded why it was exiting. See `exitIntent` |
| `ungracefulUnknown` | The app did not record an exit, or the record is damaged |

`ungracefulUnknown` is all that can be known from a missing record. It can be a crash, a forced end from Task Manager, a power loss, or an exit your app never reported. Don't label it a crash in a report or in front of a user.

**Exit intents.** The tray's Quit entry, `NimvelloDesktop.quit()`, and closing a window that does not hide to the tray all record `userQuit`. Pass another intent when you know it:

```dart
await NimvelloDesktop.quit(intent: ExitIntent.updateRestart);
```

Calls made while `quit()` is in progress share its result, and the first intent given is the one recorded. A failed quit can be tried again.

When something else ends the process, such as an installer, record the intent just before you hand over with `NimvelloDesktop.recordExitIntent(ExitIntent.updateRestart)`.

**Shutdown and sign-out.** On Windows the ledger detects the end of the session itself:

| Windows says | Recorded |
|---|---|
| The session is ending: shutdown, restart or sign-out | `systemShutdown` |
| An installer or the Store is closing the app (`ENDSESSION_CLOSEAPP`) | `updateRestart`. If the app is still running a minute later, the installer gave up and the session is active again |
| It asked to end the session and another app cancelled | Nothing; the session stays active |

An intent your app recorded earlier is kept. The native plugin writes the record before it returns from `WM_ENDSESSION`, so it does not depend on Dart still running. `DesktopEventType.sessionEnding` is reported too, for your own state, but the process can end before your code runs. Close-to-tray does not delay a shutdown. Power loss and a forced end remain `ungracefulUnknown`.

**Forced close.** On Windows, a `WM_CLOSE` that the window cannot refuse, as `taskkill` without `/F` sends it, quits the app even when `closeToTray` is on. The native plugin holds the message while the app saves the window bounds, releases the hotkeys and records the intent, `userQuit` unless one was recorded before. A second `WM_CLOSE` is not held, so an app that does not answer can still be closed. The messages of a session end are not held.

macOS and Linux do not detect a shutdown: record `ExitIntent.systemShutdown` yourself if your app learns of one, otherwise it reads as `ungracefulUnknown`.

From then on, a request to close the window ends the app even when `closeToTray` is on, so an installer can close it. If the app carries on and shows its window again, the session counts as active again. A record made because Windows ended the session stays.

On macOS, Cmd+Q and Quit in the app menu end the app without asking Nimvello, so such an exit is `ungracefulUnknown` unless your app records it:

```dart
AppLifecycleListener(
  onExitRequested: () async {
    await NimvelloDesktop.recordExitIntent(ExitIntent.userQuit);
    return AppExitResponse.exit;
  },
);
```

Hiding to the tray is not an exit. `lastState` tells you whether the session was last `starting`, `visible`, `hidden`, or `suspended`.

**What is stored.** One JSON file in the app's private data directory, with a format version, one boolean, and two of the fixed names above. It has no arguments, links, window titles, or identifiers. The file is replaced atomically, only when the state changes. The one timer runs after an installer asked the app to close.

**One writer.** The ledger starts after the single-instance claim, so a second launch never touches it. Where `singleInstance` is off or unsupported, which includes Linux, the ledger stays off and `capabilities.problems['sessionLedger']` says why.

To keep the record elsewhere, implement `SessionMarkerPort` and pass it as `sessionMarker` to `DesktopCoordinator`. Its `write` must be atomic. Session-end detection is a separate, optional `SessionEndPort`; `WindowsSessionEndAdapter` writes a file, so it works with `FileSessionMarkerAdapter`.

## Protocol / deep-link registration

`DesktopConfig.protocolSchemes` tells the coordinator which URI schemes to watch for, but the OS must know about them too. Registration is per-platform:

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
  if (event.type == DesktopEventType.notificationActivation) {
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
    case DesktopEventType.suspending:
      pauseBackgroundSync();
    case DesktopEventType.resumed:
      resumeBackgroundSync();
    default:
      break;
  }
});
```

### Platform support

| Platform | Status | Package |
|---|---|---|
| **Windows** | Supported | The package's Windows plugin forwards `WM_POWERBROADCAST` from the runner's window |
| **macOS** | Not yet supported | Needs `NSWorkspace` `willSleepNotification` / `didWakeNotification` |
| **Linux** | Not yet supported | Needs D-Bus `org.freedesktop.login1.Manager` `PrepareForSleep` |

On unsupported platforms the capability degrades gracefully: `capabilities.powerEvents` is `false` and no events are emitted. The `problems` map says why.

## Global hotkeys

System-wide shortcuts support both one-shot trigger/toggle shortcuts (`HotkeyMode.trigger`) and press/release push-to-talk shortcuts (`HotkeyMode.hold`):

```dart
// Register at startup via DesktopConfig.hotkeys, or dynamically from settings:
final result = await NimvelloDesktop.registerHotkey(
  const HotkeyDefinition(
    id: 'ptt',
    shortcut: HotkeyShortcut(
      key: HotkeyKey.space,
      modifiers: {
        HotkeyModifier.control,
        HotkeyModifier.shift,
      },
    ),
    mode: HotkeyMode.hold,
  ),
);

if (result.isConflict) {
  // Shortcut is already claimed by another app or another hotkey id.
}

// Or sync a full list of configured hotkeys from user settings:
final results = await NimvelloDesktop.setHotkeys(userHotkeys);

// Listen to events:
NimvelloDesktop.events.listen((event) {
  switch (event.type) {
    case DesktopEventType.hotkeyTriggered:
      toggleQuickWindow();
    case DesktopEventType.hotkeyPressed:
      if (event.id == 'ptt') startRecording();
    case DesktopEventType.hotkeyReleased:
      if (event.id == 'ptt') stopRecording();
    default:
      break;
  }
});
```

- **Availability & conflicts:** Check `NimvelloDesktop.capabilities.hotkeysAvailable` for platform support and `NimvelloDesktop.capabilities.hotkeyConflicts` (keyed by hotkey `id`) for registration conflicts. Use `HotkeyShortcut.tryParse('Ctrl+Shift+Space')` and `toJson()`/`fromJson()` to parse and persist user-configured shortcuts.
- **Lifecycle:** Hotkeys stay active when hiding to the tray. On system suspend, any active hold is released (`data['cancelled'] == true`) and hotkeys are unregistered; on resume, desired hotkeys are re-registered and `hotkeyConflicts` is refreshed. On `quit()` and `dispose()`, all hotkeys are unregistered cleanly.
- **Worker failures:** On Windows a command that gets no answer within `WindowsHotkeyAdapter.commandTimeout` (5 seconds) fails. If the hotkey worker stops unexpectedly, held hotkeys report a release, pending commands fail, and later registrations report `unsupported`.

### Platform support

| Platform | Status | Implementation |
|---|---|---|
| **Windows** | Supported | Win32 `RegisterHotKey` + on-demand `WH_KEYBOARD_LL` / `GetAsyncKeyState` release tracking |
| **macOS** | Not yet supported | `hotkeysAvailable` is `false` |
| **Linux** | Not yet supported | `hotkeysAvailable` is `false` |

## Desktop OS permissions

`NimvelloDesktop.osPermissions` returns an `OsPermissions`: `check`, `request` and `openSettings` for permissions of the operating system, with `checkAll` and `requestOrOpenSettings` built on them. These are not the roles and permissions of the signed-in user, which [`Nimvello.permission`](../permissions.md) answers.

```dart
// Check one or all permissions without prompting
final statuses = await NimvelloDesktop.osPermissions.checkAll();
final ax = await NimvelloDesktop.osPermissions.check(
  OsPermission.accessibility,
);

// Request access, and open the OS settings when it is denied
final mic = await NimvelloDesktop.osPermissions.requestOrOpenSettings(
  OsPermission.microphone,
);

// Open the relevant OS privacy/accessibility pane directly
await NimvelloDesktop.osPermissions.openSettings(
  OsPermission.inputMonitoring,
);
```

A platform without a permission answers `unsupported`, and `openSettings` answers `false`. A platform call that fails, or settings that don't open, throw an `OsPermissionException` with the permission and the `cause`. That includes `requestOrOpenSettings`: when the settings don't open, the `denied` status is not returned.

A class that needs these takes an `OsPermissions` in its constructor. `NimvelloDesktopPlugin(osPermissions: ...)` replaces the platform's implementation.

### Permission types and platform behavior

| Permission (`OsPermission`) | macOS (`MacOsPermissionAdapter`) | Windows (`WindowsPermissionAdapter`) | Other platforms |
|---|---|---|---|
| `microphone` | `AVCaptureDevice.authorizationStatus(for: .audio)` / `requestAccess(for: .audio)` | Reads `CapabilityAccessManager\ConsentStore\microphone` (`HKLM`, `HKCU`, and `NonPackaged`) | `unsupported` |
| `accessibility` | `AXIsProcessTrusted` / `AXIsProcessTrustedWithOptions` (`kAXTrustedCheckOptionPrompt`) | `granted` (no per-app OS prompt on Windows) | `unsupported` |
| `inputMonitoring` | `CGPreflightListenEventAccess` / `CGRequestListenEventAccess` | `granted` (no per-app OS prompt on Windows) | `unsupported` |

`openSettings` launches the corresponding macOS System Settings Privacy & Security pane (`Privacy_Microphone`, `Privacy_Accessibility`, `Privacy_ListenEvent`) or Windows Settings page (`ms-settings:privacy-microphone`, `ms-settings:easeofaccess`, `ms-settings:privacy`). On unsupported platforms, `check` and `request` return `OsPermissionStatus.unsupported` and `openSettings` returns `false`.

## Foreground detection, clipboard-preserving paste, text injection, and secure-field guard

`nimvello_desktop` also provides cross-platform OS input ports under `lib/src/input/` with Windows Win32/UIA and macOS AppKit/`CGEvent`/`AXUIElement` adapters, plus in-memory fakes for testing:

| Port | Purpose | Windows backend | macOS backend |
|---|---|---|---|
| `ForegroundAppPort` | `isAppForeground()`, `captureTarget()` (`ForegroundTarget`) | `GetForegroundWindow` / `GetWindowThreadProcessId` / `QueryFullProcessImageName` | `NSWorkspace.sharedWorkspace.frontmostApplication` (+ `AXUIElement` title) |
| `ClipboardPastePort` | `snapshot()`, `writeText()`, `restore()` | `OpenClipboard` / `EnumClipboardFormats` / `GetClipboardSequenceNumber` | `NSPasteboard.generalPasteboard` / `changeCount` |
| `TextInjectionPort` | `waitForModifiersRelease()`, `sendPasteShortcut()`, `typeText()` | `GetAsyncKeyState` / `SendInput` (`Ctrl+V` & `KEYEVENTF_UNICODE`) | `CGEventSourceFlagsState` / `CGEventPost` (`Cmd+V` & `CGEventKeyboardSetUnicodeString`) |
| `SecureFieldGuardPort` | `checkFocusedField()` (`SecureFieldCheck`) | `IUIAutomation` (`UIA_IsPasswordPropertyId`) + `ES_PASSWORD` / `EM_GETPASSWORDCHAR` | `AXUIElement` (`kAXSecureTextFieldSubrole`) |

Use `TextInjector` (also exposed via `NimvelloDesktop.textInjector` and `DesktopService.textInjector`) to coordinate clipboard-preserving paste and Unicode typing with the secure-field guard:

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

Pastes and typing on one `TextInjector` run one at a time, so a second paste cannot take the first one's temporary text for the user's clipboard. If the clipboard cannot be snapshotted, nothing is written and the result is `failed`.

The secure-field check runs after modifier keys are released, and a paste checks again right before the shortcut. It **fails open**: when the check returns `SecureFieldStatus.unavailable` the text is still injected. Pass `blockUnverifiedField: true` to return `blockedSecureField` in that case instead. It has no effect with `blockSecureField: false`.

On macOS, `AXUIElement` inspection and synthetic `CGEventPost` injection require Accessibility permission (`AXIsProcessTrusted`); when not granted, `checkFocusedField()` returns `SecureFieldStatus.unavailable`. On Linux and non-desktop platforms, these ports degrade gracefully and report `false` in `DesktopCapabilities` (`foregroundDetection`, `clipboardPaste`, `textInjection`, `secureFieldGuard`).

## Floating overlay / HUD

`OverlayHudPort` (implemented by `OverlayHudAdapter`) manages a lightweight, non-activating floating HUD window for status indicators, activity meters (`0..1`), and progress feedback without stealing keyboard focus or foreground activation from the user's active application.

```dart
if (NimvelloDesktop.capabilities.overlay) {
  await NimvelloDesktop.showOverlay(
    const OverlayHudState(
      status: 'Syncing',
      detail: 'Uploading changes',
      mode: OverlayHudMode.active,
      level: 0.4,
      anchor: OverlayHudAnchor.bottomCenter,
    ),
  );
  await NimvelloDesktop.setOverlayLevel(0.85);
  await NimvelloDesktop.updateOverlay(
    const OverlayHudState(
      status: 'Complete',
      mode: OverlayHudMode.success,
      progress: 1.0,
    ),
  );
  await NimvelloDesktop.hideOverlay();
}
```

| Type / Member | Purpose |
|---|---|
| `OverlayHudState` | Domain-agnostic state: `status`, `detail`, `mode`, `level` (`0..1`), `progress` (`0..1`), `anchor`, `margin`, `position`, `size`, `clickThrough`, `theme` |
| `OverlayHudMode` | Presentation mode (`status`, `active`, `busy`, `progress`, `success`, `warning`, `error`) |
| `OverlayHudAnchor` | Nine-point work-area anchor (`topLeft` through `bottomRight`) when `position` is `null` |
| `OverlayHudTheme` | Optional `background`, `foreground`, `accent`, `trackColor`, and `opacity` |
| `OverlayHudConfig` | Optional default layout/theme configuration (`DesktopConfig.overlay`) |

Platform behavior:

- **Windows**: layered / topmost non-activating tool window (`WS_EX_NOACTIVATE`, `WS_EX_TOPMOST`, `WS_EX_LAYERED`, `WS_EX_TOOLWINDOW`, and `WS_EX_TRANSPARENT` when `clickThrough` is `true`), shown via `SW_SHOWNOACTIVATE`.
- **macOS**: non-activating `NSPanel` (`NSWindowStyleMaskNonactivatingPanel`, `NSFloatingWindowLevel`, `NSWindowCollectionBehaviorCanJoinAllSpaces`, `NSWindowCollectionBehaviorFullScreenAuxiliary`, `hidesOnDeactivate = false`, and `VisualEffect.hud`), shown without activating the app.

`showOverlay`, `updateOverlay`, and `setOverlayLevel` throw `UnsupportedError` when `capabilities.overlay` is `false`; `hideOverlay()` is a safe no-op when unavailable or already hidden. Custom `DesktopService` implementations must implement the overlay getters and methods.

## Rail layout

`DesktopRailLayout` places a fixed navigation rail beside a body that fills the rest of the window:

```dart
DesktopRailLayout(
  rail: AppDestinations(selected: selected, onSelected: open),
  railFooter: const AccountButton(),
  divider: const VerticalDivider(width: 1),
  body: pages[selected],
)
```

Use it when `AdaptiveShell` from `nimvello_flutter_ui` does not fit, for example when the rail holds a call panel or a dialpad. It has no destinations and no routing, so navigation stays in your app.

| Parameter | Default | Purpose |
|---|---|---|
| `rail` | required | Content at the top of the rail |
| `railFooter` | `null` | Content at the bottom edge while there is room, after `rail` when it scrolls |
| `body` | required | Main content. It gets the exact remaining size, so a `ListView` works directly |
| `divider` | `null` | Placed between the rail and the body |
| `railWidth` | `80` | Rail width at the default text size |
| `maxRailTextScale` | `1.5` | How far the rail may widen when the user enlarges text |

The rail and the body scroll separately, and Tab visits the whole rail before the body.

### Replace `IntrinsicHeight`

A rail that fills the height and scrolls when it has to is often built with `IntrinsicHeight` around a `Column` with a `Spacer`. Flutter then measures the whole rail before it lays it out, on every resize. To move away from that, split the column at the `Spacer`: what was above it becomes `rail`, and what was below it becomes `railFooter`. `rail` can't contain `Expanded` or `Spacer`, because its height is not limited.

The same approach works for any panel that should fill the height or scroll. Give a `Column` a minimum height and space its children, with no `IntrinsicHeight`:

```dart
LayoutBuilder(
  builder: (context, constraints) => SingleChildScrollView(
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: constraints.maxHeight),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [history, dialpad],
      ),
    ),
  ),
)
```

The widget test for this layout resizes the window 120 times and checks that the rail is laid out once and never asked for its intrinsic size. It counts layout work and does not measure frame times on a real window.

## Testing

Import `package:nimvello_desktop/testing.dart`. It has in-memory fakes of the ports below, and `FakeOsPermissions`.

- `FakeWindowPort` — tracks show/hide/close/bounds, minimum size, size, title bar style and colors, button visibility, `dockIconVisible`, and `alwaysOnTop` (set `supportsAlwaysOnTop` or `ignoreAlwaysOnTop` to simulate a platform that can't pin, or `alwaysOnTop = false` and call `onAlwaysOnTopLost` to unpin from outside); call `onForcedClose` to send a forced close
- `FakeTrayPort` — exposes `onActivate`/`onShow`/`onQuit` triggers; tracks `iconAsset`, `isTemplate`, `tooltip`, `menuItems`
- `FakeAutoStartPort` — in-memory enabled flag
- `FakeSingleInstancePort` — controllable claim success
- `FakeStartupPort` — whether the runner keeps the window hidden at the first frame
- `FakeLinkPort` — settable initial link and stream
- `FakePowerPort` — emits power signals on demand
- `FakeHotkeyPort` — simulates registrations, conflicts, and `trigger()`/`press()`/`release()` signals
- `FakeDesktopStoragePort` — `Map<String, String>` backed storage with controllable failures
- `FakeSessionMarkerPort` — in-memory session record with a write history and controllable failures
- `FakeSessionEndPort` — ends the session as a shutdown or an installer does
- `FakeForegroundAppPort` — controllable foreground status and `ForegroundTarget`
- `FakeClipboardPastePort` — in-memory multi-format snapshot/restore with external-write simulation
- `FakeTextInjectionPort` — records modifier waits, paste shortcuts, and Unicode typing in order
- `FakeSecureFieldGuardPort` — controllable `SecureFieldStatus` (`standard`, `secure`, `unavailable`)
- `FakeOverlayHudPort` — tracks show/hide/update/level history without stealing focus

The coordinator is fully testable without native dependencies or a desktop environment.

`FakeOsPermissions` has settable statuses and request outcomes, records each call, and simulates an unsupported (`supported`) or failing (`fails`) platform, or settings that don't open (`openSettingsFails`). Without a desktop service, install it as a plugin:

```dart
final os = FakeOsPermissions();
await Nimvello.testBoot(plugins: [os]);
```
