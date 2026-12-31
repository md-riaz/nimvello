import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'event.dart';
import 'hotkey/hotkey.dart';
import 'input/text_injection.dart';
import 'overlay/overlay_hud.dart';
import 'session/session_ledger.dart';

/// Native title bar, no title bar, or content underneath the title bar.
enum TitleBarStyle { normal, hidden, customTitleBar }

/// Active caption coloring implementation reported in [DesktopCapabilities].
enum TitleBarCaptionMode {
  /// OS default caption is active (no custom caption colors applied).
  system,

  /// Native OS caption coloring is active (e.g. Windows 11 DWM attributes).
  native,

  /// Flutter-rendered caption fallback is active (e.g. Windows 10 when native
  /// caption colors are unsupported and [DesktopConfig.titleBarFallback]
  /// is enabled).
  flutterFallback,
}

/// Caption colors. Any omitted color uses the system default.
final class TitleBarTheme {
  const TitleBarTheme({this.background, this.foreground, this.border});

  final Color? background;
  final Color? foreground;
  final Color? border;
}

/// A custom entry in the tray context menu, inserted between the built-in
/// Show and Quit items.
final class TrayMenuItem {
  const TrayMenuItem({
    required this.id,
    required this.label,
    this.onTap,
    this.enabled = true,
    this.checked,
  });

  /// Stable identifier used by the coordinator to match updates to existing
  /// native menu items.
  final String id;
  final String label;

  /// Called when the user clicks this entry. `null` makes the item inert
  /// (useful for status display).
  final void Function()? onTap;
  final bool enabled;

  /// `null` -> normal item, `true`/`false` -> checkbox item.
  final bool? checked;
}

/// The tray icon and its two built-in menu entries.
final class TrayConfig {
  const TrayConfig({
    required this.iconAsset,
    this.tooltip,
    this.showLabel = 'Show',
    this.quitLabel = 'Quit',
    this.customItems = const [],
    this.isTemplate = false,
  });

  /// Flutter asset path of the tray icon, e.g. `assets/tray.ico`.
  final String iconAsset;
  final String? tooltip;

  /// Label of the menu entry that restores and focuses the window.
  final String showLabel;

  /// Label of the menu entry that quits the app.
  final String quitLabel;

  /// Custom menu entries inserted between Show and Quit.
  final List<TrayMenuItem> customItems;

  /// Whether the tray icon is rendered as a monochrome template image (used on
  /// macOS so the menu bar icon adapts to light and dark appearances).
  final bool isTemplate;
}

/// How [DesktopService] behaves for one app.
final class DesktopConfig {
  const DesktopConfig({
    required this.appId,
    required this.appName,
    this.launchArguments = const [],
    this.tray,
    this.closeToTray = false,
    this.startHidden = false,
    this.singleInstance = true,
    this.protocolSchemes = const {},
    this.autoStartArgument = '--autostart',
    this.deduplicationWindow = const Duration(seconds: 2),
    this.titleBarStyle = TitleBarStyle.normal,
    this.titleBarTheme,
    this.titleBarFallback = false,
    this.windowButtonVisibility = true,
    this.minimumSize,
    this.initialSize,
    this.persistWindowBounds = true,
    this.hotkeys = const [],
    this.hideDockIconWhenHidden = false,
    this.overlay,
    this.sessionLedger = false,
  }) : assert(
         !closeToTray || tray != null,
         'closeToTray needs a tray configuration',
       );

  /// Stable identifier of the app, used for the single-instance channel and
  /// the auto-start entry. Keep it unchanged across releases.
  final String appId;

  /// Name shown for the auto-start entry.
  final String appName;

  /// The arguments `main` received.
  final List<String> launchArguments;

  /// Tray icon to create, or `null` for none.
  final TrayConfig? tray;

  /// Hide the window to the tray when the user closes it. Applies only once
  /// the tray icon exists; otherwise the window closes normally.
  final bool closeToTray;

  /// Start the app hidden in the system tray instead of showing the main
  /// window on launch. Applies only when a tray icon is configured and ready;
  /// otherwise the window remains visible.
  final bool startHidden;

  /// Allow one running copy. A second launch hands its arguments to the first
  /// and exits.
  final bool singleInstance;

  /// URI schemes the app is registered for, lower case, without `://`.
  /// A secondary launch whose arguments contain a link with one of these
  /// schemes is reported as a protocol activation.
  final Set<String> protocolSchemes;

  /// Argument added to the auto-start command line, so the app can tell an
  /// automatic launch from one the user made.
  final String autoStartArgument;

  /// How long an activation is remembered for duplicate suppression.
  final Duration deduplicationWindow;

  final TitleBarStyle titleBarStyle;

  /// Initial native caption colors. Null leaves the system defaults in place.
  final TitleBarTheme? titleBarTheme;

  /// Whether to switch to a Flutter-rendered caption fallback when native
  /// caption colors are unsupported (e.g. Windows 10) and [titleBarTheme] is
  /// set.
  ///
  /// Apps enabling this must wrap their UI in [TitleBarFrame] so the
  /// fallback caption and window controls render when
  /// [DesktopCapabilities.titleBarCaptionMode] is
  /// [TitleBarCaptionMode.flutterFallback].
  final bool titleBarFallback;
  final bool windowButtonVisibility;

  /// Minimum window size, or null to leave the platform default.
  final Size? minimumSize;

  /// Startup size, overridden by saved window bounds when available.
  final Size? initialSize;

  /// Whether window bounds are restored on startup and saved on close or quit.
  final bool persistWindowBounds;

  /// Global hotkeys to register during [DesktopService.initialize].
  final List<HotkeyDefinition> hotkeys;

  /// Whether hiding the window also hides the macOS Dock icon (switching the
  /// activation policy to accessory while hidden and back to regular when
  /// shown). Ignored on platforms without a Dock.
  final bool hideDockIconWhenHidden;

  /// Optional defaults for the floating overlay / HUD window.
  final OverlayHudConfig? overlay;

  /// Whether to record how each session ends, so that the next one can read it
  /// from [DesktopService.previousSession].
  ///
  /// Needs [singleInstance], because only the process that owns the instance
  /// may write the record. Where that is off or unsupported, the ledger stays
  /// off and [DesktopCapabilities.problems] says so under `sessionLedger`.
  final bool sessionLedger;

  /// Whether this process was started by the auto-start entry.
  bool get launchedByAutoStart => launchArguments.contains(autoStartArgument);
}

/// What works on this machine, known after
/// [DesktopService.initialize].
final class DesktopCapabilities {
  const DesktopCapabilities({
    this.window = false,
    this.tray = false,
    this.autoStart = false,
    this.singleInstance = false,
    this.protocolLinks = false,
    this.powerEvents = false,
    this.hotkeysAvailable = false,
    this.foregroundDetection = false,
    this.clipboardPaste = false,
    this.textInjection = false,
    this.secureFieldGuard = false,
    this.overlay = false,
    this.alwaysOnTop = false,
    this.titleBarCaptionMode = TitleBarCaptionMode.system,
    this.problems = const {},
    this.hotkeyConflicts = const {},
  });

  /// Close interception and show/hide.
  final bool window;
  final bool tray;
  final bool autoStart;
  final bool singleInstance;
  final bool protocolLinks;

  /// Suspend and resume.
  final bool powerEvents;

  /// Whether system-wide global hotkeys are available on this platform.
  final bool hotkeysAvailable;

  /// Foreground window / application detection.
  final bool foregroundDetection;

  /// Clipboard snapshot / restore for non-destructive paste.
  final bool clipboardPaste;

  /// Synthetic paste shortcut and Unicode text injection.
  final bool textInjection;

  /// Focused password / secure input detection.
  final bool secureFieldGuard;

  /// Non-activating floating overlay / HUD window.
  final bool overlay;

  /// Keeping the window above other windows.
  final bool alwaysOnTop;

  /// Active caption coloring implementation.
  final TitleBarCaptionMode titleBarCaptionMode;

  /// Session lock and unlock. Not provided by any selected package, so it is
  /// reported as unsupported instead of being implemented natively.
  bool get lockEvents => false;

  /// Why a capability is off, keyed by capability name.
  final Map<String, String> problems;

  /// Hotkeys that could not be registered due to conflicts, keyed by hotkey id.
  final Map<String, String> hotkeyConflicts;

  @override
  String toString() =>
      'DesktopCapabilities(window: $window, tray: $tray, '
      'autoStart: $autoStart, singleInstance: $singleInstance, '
      'protocolLinks: $protocolLinks, powerEvents: $powerEvents, '
      'hotkeysAvailable: $hotkeysAvailable, '
      'foregroundDetection: $foregroundDetection, '
      'clipboardPaste: $clipboardPaste, textInjection: $textInjection, '
      'secureFieldGuard: $secureFieldGuard, overlay: $overlay, '
      'alwaysOnTop: $alwaysOnTop, '
      'titleBarCaptionMode: $titleBarCaptionMode, '
      'lockEvents: $lockEvents, problems: $problems, '
      'hotkeyConflicts: $hotkeyConflicts)';
}

/// Desktop lifecycle for one app window.
abstract interface class DesktopService {
  /// Lifecycle and activation events, in the order they happened. Events that
  /// arrive before the first listener (a cold-start link, for example) are
  /// kept and delivered to it.
  Stream<DesktopEvent> get events;

  /// What works here. All `false` before [initialize] completes.
  DesktopCapabilities get capabilities;

  /// Foreground detection, clipboard-preserving paste, Unicode text injection,
  /// and secure-field guard coordinator.
  TextInjector get textInjector;

  /// Sets up the window, tray, single instance, links, and power events.
  /// A part that fails is turned off and listed in
  /// [DesktopCapabilities.problems]; the rest keeps working.
  Future<void> initialize();

  /// Restores the window, and focuses it unless [focus] is `false`.
  Future<void> show({bool focus = true});

  /// Hides the window.
  Future<void> hide();

  /// Updates the minimum window size.
  Future<void> setMinimumSize(Size size);

  /// Resizes the window.
  Future<void> setSize(Size size);

  /// Whether the window is currently in compact mode.
  bool get isCompactWindow;

  /// Toggles between normal window bounds and [compactSize].
  Future<void> toggleCompactWindow(Size compactSize);

  /// Whether the window is pinned above other windows.
  ValueListenable<bool> get alwaysOnTop;

  /// Pins or unpins the window, and saves the choice for the next launch, where
  /// [initialize] reapplies it. A save that fails is listed in
  /// [DesktopCapabilities.problems] under `alwaysOnTop`.
  ///
  /// Throws [UnsupportedError] when [DesktopCapabilities.alwaysOnTop] is `false`
  /// or the platform ignores the change.
  Future<void> setAlwaysOnTop(bool value);

  /// Updates the title bar style.
  Future<void> setTitleBarStyle(TitleBarStyle style);

  /// Active title bar theme, if any.
  TitleBarTheme? get titleBarTheme;

  /// Notifies listeners when [titleBarTheme] or
  /// [DesktopCapabilities.titleBarCaptionMode] changes.
  Listenable get titleBarListenable;

  /// Updates native caption colors (or the Flutter caption fallback when
  /// enabled). Null restores the system defaults. Failures are reported in
  /// [capabilities] under `titleBarTheme`.
  Future<void> setTitleBarTheme(TitleBarTheme? theme);

  /// Updates native window control button visibility.
  Future<void> setWindowButtonVisibility(bool visible);

  /// Shows or hides the app's Dock icon (switching macOS activation policy
  /// between regular and accessory). Clean no-op on platforms without a Dock.
  Future<void> setDockIconVisible(bool visible);

  /// How the session before this one ended.
  ///
  /// [PreviousSession.none] until [initialize] completes, and always when
  /// [DesktopConfig.sessionLedger] is off.
  PreviousSession get previousSession;

  /// Records why the app is about to exit, for an exit that does not go through
  /// [quit], such as an installer that ends the process.
  ///
  /// Does nothing when the session ledger is off. Afterwards, a request to close
  /// the window ends the app, even with [DesktopConfig.closeToTray]. If the app
  /// keeps running, the next window or power change marks the session active
  /// again.
  Future<void> recordExitIntent(ExitIntent intent);

  /// Closes the window for real, bypassing close-to-tray.
  ///
  /// [intent] is what the session ledger records. It defaults to the intent
  /// given to [recordExitIntent], or else to [ExitIntent.userQuit].
  Future<void> quit({ExitIntent? intent});

  /// Turns launching at login on or off. Throws [UnsupportedError] when
  /// [DesktopCapabilities.autoStart] is `false`.
  Future<void> setAutoStart(bool enabled);

  /// Whether the app launches at login. `false` when unsupported.
  Future<bool> isAutoStartEnabled();

  /// Reports that the user activated a notification. The activation joins the
  /// same ordered, de-duplicated event stream as protocol activations and
  /// secondary launches.
  void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  });

  /// Replaces the tray icon. Throws [UnsupportedError] when tray is off.
  ///
  /// When [isTemplate] is provided, updates whether the icon is treated as a
  /// monochrome template image (used on macOS menu bars).
  Future<void> setTrayIcon(String assetPath, {bool? isTemplate});

  /// Updates the tray tooltip. Throws [UnsupportedError] when tray is off.
  Future<void> setTrayTooltip(String? tooltip);

  /// Replaces the custom menu entries between Show and Quit.
  /// Throws [UnsupportedError] when tray is off.
  Future<void> setTrayMenuItems(List<TrayMenuItem> items);

  /// Currently active global hotkeys, keyed by hotkey id.
  Map<String, HotkeyDefinition> get registeredHotkeys;

  /// Registers or updates a global hotkey at runtime.
  Future<HotkeyRegistrationResult> registerHotkey(HotkeyDefinition hotkey);

  /// Unregisters the global hotkey with [id], if registered.
  Future<void> unregisterHotkey(String id);

  /// Replaces the active global hotkeys with [hotkeys], keeping unchanged
  /// registrations intact and reporting per-hotkey results.
  Future<Map<String, HotkeyRegistrationResult>> setHotkeys(
    List<HotkeyDefinition> hotkeys,
  );

  /// Unregisters all currently active global hotkeys.
  Future<void> unregisterAllHotkeys();

  /// Whether the floating overlay / HUD is currently visible.
  bool get isOverlayVisible;

  /// Current floating overlay state, or `null` when hidden.
  OverlayHudState? get overlayState;

  /// Shows (or updates while visible) the non-activating floating overlay
  /// without stealing foreground focus.
  /// Throws [UnsupportedError] when [DesktopCapabilities.overlay] is
  /// `false`.
  Future<void> showOverlay(OverlayHudState state);

  /// Updates the floating overlay state without stealing foreground focus.
  /// Throws [UnsupportedError] when [DesktopCapabilities.overlay] is
  /// `false`.
  Future<void> updateOverlay(OverlayHudState state);

  /// Updates the normalized `0..1` meter/progress level on the floating overlay
  /// without stealing focus.
  /// Throws [UnsupportedError] when [DesktopCapabilities.overlay] is
  /// `false`.
  Future<void> setOverlayLevel(double? level);

  /// Hides the floating overlay if visible (no-op when unavailable or hidden).
  Future<void> hideOverlay();

  Future<void> dispose();
}
