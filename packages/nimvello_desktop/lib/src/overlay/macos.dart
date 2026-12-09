import 'package:nativeapi/nativeapi.dart' as nativeapi;

import 'overlay_hud.dart';

/// Declarative macOS `NSPanel` contract for a non-activating floating overlay.
///
/// Mirrors AppKit's:
/// - `NSWindowStyleMaskNonactivatingPanel`
/// - `NSFloatingWindowLevel`
/// - `NSWindowCollectionBehaviorCanJoinAllSpaces`
/// - `NSWindowCollectionBehaviorFullScreenAuxiliary`
final class MacosOverlayPanelSpec {
  const MacosOverlayPanelSpec({
    this.nonActivatingPanel = true,
    this.floatingWindowLevel = true,
    this.canJoinAllSpaces = true,
    this.fullScreenAuxiliary = true,
    this.hidesOnDeactivate = false,
    this.canBecomeKeyWindow = false,
    this.canBecomeMainWindow = false,
    this.hudVisualEffect = true,
  });

  final bool nonActivatingPanel;
  final bool floatingWindowLevel;
  final bool canJoinAllSpaces;
  final bool fullScreenAuxiliary;
  final bool hidesOnDeactivate;
  final bool canBecomeKeyWindow;
  final bool canBecomeMainWindow;
  final bool hudVisualEffect;
}

/// Minimal surface for configuring a macOS `NSPanel` overlay window, enabling
/// verification on non-macOS test hosts.
abstract interface class MacosPanelTarget {
  void setFrameless(bool frameless);
  void setFocusable(bool focusable);
  void setNonActivating(bool nonActivating);
  void setAlwaysOnTop(bool alwaysOnTop);
  void setVisibleOnAllWorkspaces(bool visibleOnAllWorkspaces);
  void setVisibleOnFullScreen(bool visibleOnFullScreen);
  void setVisibleInTaskbar(bool visibleInTaskbar);
  void setHasShadow(bool hasShadow);
  void setHudVisualEffect(bool enabled);
  void setIgnoreMouseEvents(bool ignoreMouseEvents);
  void setOpacity(double opacity);
}

/// Live macOS target backed by `nativeapi.Window` (`NativeApiNonActivatingPanel`).
final class NativeApiMacosPanelTarget implements MacosPanelTarget {
  const NativeApiMacosPanelTarget(this._window);

  final nativeapi.Window _window;

  @override
  void setFrameless(bool frameless) {
    _window.setFrameless(frameless);
  }

  @override
  void setFocusable(bool focusable) {
    _window.isFocusable = focusable;
  }

  @override
  void setNonActivating(bool nonActivating) {
    _window.isNonActivating = nonActivating;
  }

  @override
  void setAlwaysOnTop(bool alwaysOnTop) {
    _window.isAlwaysOnTop = alwaysOnTop;
  }

  @override
  void setVisibleOnAllWorkspaces(bool visibleOnAllWorkspaces) {
    _window.isVisibleOnAllWorkspaces = visibleOnAllWorkspaces;
  }

  @override
  void setVisibleOnFullScreen(bool visibleOnFullScreen) {
    _window.setVisibleOnFullScreen(visibleOnFullScreen);
  }

  @override
  void setVisibleInTaskbar(bool visibleInTaskbar) {
    _window.isVisibleInTaskbar = visibleInTaskbar;
  }

  @override
  void setHasShadow(bool hasShadow) {
    _window.hasShadow = hasShadow;
  }

  @override
  void setHudVisualEffect(bool enabled) {
    _window.setVisualEffect(
      enabled ? nativeapi.VisualEffect.hud : nativeapi.VisualEffect.none,
    );
  }

  @override
  void setIgnoreMouseEvents(bool ignoreMouseEvents) {
    _window.setIgnoreMouseEvents(ignoreMouseEvents, false);
  }

  @override
  void setOpacity(double opacity) {
    _window.opacity = opacity;
  }
}

/// Applies macOS `NSPanel` floating overlay settings to [target].
void applyMacosOverlayPanel(
  MacosPanelTarget target, {
  required OverlayHudState state,
  MacosOverlayPanelSpec spec = const MacosOverlayPanelSpec(),
}) {
  target.setFrameless(true);
  target.setFocusable(spec.canBecomeKeyWindow);
  target.setNonActivating(spec.nonActivatingPanel);
  target.setAlwaysOnTop(spec.floatingWindowLevel);
  target.setVisibleOnAllWorkspaces(spec.canJoinAllSpaces);
  target.setVisibleOnFullScreen(spec.fullScreenAuxiliary);
  target.setVisibleInTaskbar(false);
  target.setHasShadow(true);
  target.setHudVisualEffect(spec.hudVisualEffect);
  target.setIgnoreMouseEvents(state.clickThrough);
  target.setOpacity(state.theme?.clampedOpacity ?? 0.94);
}

/// Configures a [nativeapi.Window] as a macOS non-activating `NSPanel` HUD.
void configureMacosOverlayWindow(
  nativeapi.Window window,
  OverlayHudState state, {
  MacosOverlayPanelSpec spec = const MacosOverlayPanelSpec(),
}) {
  applyMacosOverlayPanel(
    NativeApiMacosPanelTarget(window),
    state: state,
    spec: spec,
  );
}
