# ADR: Desktop package selection for nimvello_desktop

**Status**: Accepted
**Date**: 2024-11-11

## Context

Nimvello needs a desktop lifecycle package that covers window management, tray icons, single instance, deep links, auto-start, and power events. The selected packages must resolve together on the baseline (Flutter >=3.47.0, Dart >=3.13.0) without version conflicts.

## Decision

| Capability | Package | Version |
|---|---|---|
| Window | window_manager | ^0.7.1 |
| Tray | tray_manager | ^0.9.1 |
| Auto-start | nativeapi (`LaunchAtLogin`) | ^0.6.2 |
| Deep links | app_links | ^7.2.2 |
| Single instance | windows_single_instance | ^1.2.0 |
| Sleep/wake | power_state_monitor | ^0.1.2 |

### Rejected: launch_at_startup

`launch_at_startup ^0.5.1` depends on `win32 ^5.x`. `flutter_secure_storage ^11.x` (used by nimvello for secure token storage) depends on `win32 ^6.x`. These ranges are incompatible. nativeapi's `LaunchAtLogin` provides the same API without the conflict.

### Rejected: session lock/unlock

No stable Flutter package provides session lock/unlock on Windows. `DesktopCapabilities.lockEvents` is `false` and can be implemented later without breaking changes.

### Amended 2026-12-22: Windows startup in our own native code

`windows_single_instance` decides after the engine has started, so a second launch costs an engine and can show an empty window. No Flutter package can act earlier, because plugins load with the engine. `nimvello_desktop` therefore ships a small C API that the runner calls first in `wWinMain`. It owns the single instance and the native startup window, and Dart connects to it through `SingleInstancePort` and `StartupPort`. `windows_single_instance` stays as the fallback for runners that do not call it. See [Windows startup](../packages/desktop.md#windows-startup).

### Amended 2026-12-24: sleep and wake in our own native code

`power_state_monitor` unregisters its channel handler in its destructor, which crashes a Windows app at exit. The Windows plugin of `nimvello_desktop` now forwards `WM_POWERBROADCAST` itself, behind the same `PowerPort`. The dependency was Windows only, so other platforms lose nothing.

## Consequences

- The packages resolve together with `win32 6.4.0`.
- `window_manager` 0.6 and `tray_manager` 0.8 both use nativeapi internally — no duplicate native layer.
- The port-based architecture means a package can be swapped without touching the coordinator or any app code.
