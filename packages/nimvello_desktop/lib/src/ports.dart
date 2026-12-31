/// The seams between [DesktopCoordinator] and the platform. Each port
/// is implemented once over a desktop package and once as a fake; none of
/// them exposes a package type.
library;

import 'dart:ui';

import 'hotkey/hotkey.dart';
import 'session/session_ledger.dart';
import 'service.dart';

/// A window's position and size in screen coordinates.
class WindowBounds {
  const WindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  factory WindowBounds.fromJson(Map<String, Object?> json) => WindowBounds(
    x: (json['x']! as num).toDouble(),
    y: (json['y']! as num).toDouble(),
    width: (json['width']! as num).toDouble(),
    height: (json['height']! as num).toDouble(),
  );

  final double x;
  final double y;
  final double width;
  final double height;

  /// Sentinel coordinate emitted by Windows for minimized windows (`-32000`).
  static const double minValidCoordinate = -32000;

  /// Whether all coordinates are finite, above the Windows minimized sentinel,
  /// and represent a non-degenerate size.
  bool get isValid =>
      x.isFinite &&
      y.isFinite &&
      width.isFinite &&
      height.isFinite &&
      x > minValidCoordinate &&
      y > minValidCoordinate &&
      width > 0 &&
      height > 0;

  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'width': width,
    'height': height,
  };

  @override
  bool operator ==(Object other) =>
      other is WindowBounds &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'WindowBounds($x, $y, $width x $height)';
}

/// Optional window capability for resolving saved bounds against displays.
abstract interface class DisplayPort {
  /// Current usable display areas in the same logical coordinates as window
  /// bounds. An empty list means the backend has no usable display geometry.
  Future<List<Rect>> getWorkAreas();
}

/// A [WindowPort] that can hold back a close the app cannot refuse, so that it
/// can quit in order. On Windows that is a `WM_CLOSE`, as `taskkill` without
/// `/F` sends it. A session end is not one.
abstract interface class ForcedClosePort {
  /// Set before [WindowPort.attach]. The window stays open after the call, and
  /// the receiver must close it.
  set onForcedClose(void Function()? callback);
}

/// A [WindowPort] that can keep its window above other windows.
abstract interface class AlwaysOnTopPort {
  /// Whether this platform honours it.
  bool get supportsAlwaysOnTop;

  /// Pins or unpins the window and reads the value back. Throws
  /// [UnsupportedError], leaving the window as it was, when the platform ignores
  /// the change.
  Future<void> setAlwaysOnTop(bool value);

  /// Set before [WindowPort.attach]. Called when the user unpinned the window
  /// outside the app, as with a window manager's menu. The port has then given
  /// up the pin.
  set onAlwaysOnTopLost(void Function()? callback);
}

/// The app's main window.
abstract interface class WindowPort {
  /// Starts intercepting close requests. Returns `false` when the platform has
  /// no window (e.g. headless or test). [onCloseRequested] returns whether
  /// the window may close.
  Future<bool> attach({required bool Function() onCloseRequested});

  Future<void> show({required bool focus});

  /// Hides the window. When [skipTaskbar] is `true`, also removes the window
  /// from the taskbar (used for tray-first startup).
  Future<void> hide({bool skipTaskbar = false});

  Future<void> setMinimumSize(Size size);

  Future<void> setSize(Size size);

  Future<void> setTitleBarStyle(TitleBarStyle style);

  Future<void> setTitleBarTheme(TitleBarTheme? theme);

  Future<void> setWindowButtonVisibility(bool visible);

  /// Shows or hides the Dock icon on platforms that support it (e.g. macOS
  /// regular vs accessory activation policy).
  Future<void> setDockIconVisible(bool visible);

  /// Asks the window to close; [attach]'s callback still decides.
  Future<void> close();

  Future<void> detach();

  /// The window's current bounds, or `null` when unavailable.
  Future<WindowBounds?> getBounds();

  Future<void> setBounds(WindowBounds bounds);
}

/// Small string key-value storage, used to remember the window bounds.
abstract interface class DesktopStoragePort {
  Future<String?> get(String key);

  Future<void> set(String key, String value);
}

/// Durable storage for the single marker of `SessionLedger`.
///
/// A write must be atomic: after a crash, [read] returns either the old marker
/// or the new one.
abstract interface class SessionMarkerPort {
  /// The stored marker, or `null` when there is none.
  Future<String?> read();

  Future<void> write(String marker);
}

/// Notice that the system is ending the session, for the session ledger.
///
/// The system can end the process right after it announces this, so the native
/// side writes the marker itself, with bytes it was armed with beforehand.
abstract interface class SessionEndPort {
  /// Sets what to write if the session ends now: [shutdownMarker] for a
  /// shutdown or sign-out, [closeAppMarker] when an installer closes the app.
  Future<void> arm({
    required String shutdownMarker,
    required String closeAppMarker,
  });

  /// Writes nothing from now on.
  Future<void> disarm();

  /// The session is ending: [ExitIntent.systemShutdown], or
  /// [ExitIntent.updateRestart] when an installer closes the app.
  Stream<ExitIntent> get ending;
}

/// The tray icon.
abstract interface class TrayPort {
  /// Creates the icon and its menu. Returns `false` when the platform has no
  /// tray.
  Future<bool> setup({
    required TrayConfig config,
    required void Function() onActivate,
    required void Function() onShow,
    required void Function() onQuit,
  });

  /// Replaces the tray icon image. [assetPath] is a Flutter asset path.
  ///
  /// When [isTemplate] is provided, updates whether the image is rendered as a
  /// template icon (used on macOS menu bars).
  Future<void> setIcon(String assetPath, {bool? isTemplate});

  /// Updates the hover tooltip.
  Future<void> setTooltip(String? tooltip);

  /// Rebuilds the context menu with custom items between Show and Quit.
  Future<void> setMenuItems({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  });

  Future<void> dispose();
}

/// Launching the app at login.
abstract interface class AutoStartPort {
  /// Prepares the entry. Returns `false` when the platform cannot do it.
  Future<bool> setup({
    required String appId,
    required String appName,
    required List<String> arguments,
  });

  Future<void> setEnabled(bool enabled);

  Future<bool> isEnabled();
}

/// One running copy of the app.
abstract interface class SingleInstancePort {
  /// Claims the primary role. In a second copy this hands [arguments] to the
  /// primary and ends the process. Returns `false` when unsupported.
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  });
}

/// The runner's decision whether to show the window at the first frame.
abstract interface class StartupPort {
  /// Decides whether the window stays hidden at the first frame. The user can
  /// still open it by launching the app again.
  Future<void> setStartHidden(bool hidden);

  /// Whether the runner keeps the window hidden at the first frame, for example
  /// because the system launched the app at login.
  Future<bool> isHidden();
}

/// Links that open the app.
abstract interface class LinkPort {
  /// The link that started the app, if any.
  Future<Uri?> initialLink();

  /// Links received while running.
  Stream<Uri> get links;
}

/// A change in the system's power state.
enum PowerSignal { suspending, resumed }

/// Sleep and wake notifications.
abstract interface class PowerPort {
  /// Starts listening. Returns `false` when unsupported.
  Future<bool> start();

  Stream<PowerSignal> get signals;

  Future<void> stop();
}

/// Kind of input event emitted by [HotkeyPort].
enum HotkeySignalKind { triggered, pressed, released }

/// Raw activation or release signal from [HotkeyPort].
final class HotkeySignal {
  const HotkeySignal({required this.id, required this.kind});

  final String id;
  final HotkeySignalKind kind;

  @override
  bool operator ==(Object other) =>
      other is HotkeySignal && other.id == id && other.kind == kind;

  @override
  int get hashCode => Object.hash(id, kind);

  @override
  String toString() => 'HotkeySignal(id: $id, kind: ${kind.name})';
}

/// System-wide global hotkeys.
abstract interface class HotkeyPort {
  /// Starts listening for global hotkeys. Returns `false` when global hotkeys
  /// are unsupported on this platform.
  Future<bool> start();

  /// Activation and press/release signals for registered hotkeys.
  Stream<HotkeySignal> get signals;

  /// Registers [hotkey] for global listening.
  Future<HotkeyRegistrationResult> register(HotkeyDefinition hotkey);

  /// Unregisters the hotkey with [id], if currently registered.
  Future<void> unregister(String id);

  /// Unregisters all currently registered hotkeys.
  Future<void> unregisterAll();

  /// Unregisters all hotkeys and tears down native resources.
  Future<void> stop();
}
