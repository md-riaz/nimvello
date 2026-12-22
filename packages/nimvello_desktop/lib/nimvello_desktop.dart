/// Desktop lifecycle for Nimvello apps: close-to-tray, single instance, protocol
/// activation, auto-start, and suspend/resume as one event stream.
library;

export 'src/adapters/auto_start_adapter.dart';
export 'src/adapters/hotkey_adapter.dart';
export 'src/adapters/link_adapter.dart';
export 'src/adapters/permissions_adapter.dart';
export 'src/adapters/power_adapter.dart';
export 'src/adapters/session_marker_adapter.dart';
export 'src/adapters/single_instance_adapter.dart';
export 'src/adapters/storage_adapter.dart';
export 'src/adapters/tray_adapter.dart';
export 'src/adapters/window_adapter.dart';
export 'src/config_extension.dart';
export 'src/coordinator.dart';
export 'src/event.dart';
export 'src/ports.dart';
export 'src/service.dart';
export 'src/session/session_ledger.dart';
export 'src/startup.dart';
export 'src/hotkey/hotkey.dart';
export 'src/input/clipboard_paste.dart';
export 'src/input/foreground_window.dart';
export 'src/input/macos.dart';
export 'src/input/platform.dart';
export 'src/input/secure_field_guard.dart';
export 'src/input/text_injection.dart';
export 'src/input/windows.dart';
export 'src/permissions/macos.dart';
export 'src/permissions/permissions.dart';
export 'src/permissions/windows.dart';
export 'src/testing.dart';
export 'src/facade.dart';
export 'src/plugin.dart';
export 'src/overlay/adapter.dart';
export 'src/overlay/overlay_hud.dart';
export 'src/widgets/rail_layout.dart';
export 'src/widgets/title_bar_frame.dart';
