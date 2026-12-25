import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart' show TargetPlatform;

import 'macos.dart';
import 'overlay_hud.dart';
import 'surface.dart';
import 'windows.dart';

/// [OverlayHudPort] over native Windows (`WS_EX_NOACTIVATE` / `WS_EX_TOPMOST`)
/// and macOS (`NSPanel` with `NSWindowStyleMaskNonactivatingPanel`,
/// `NSFloatingWindowLevel`, and `CanJoinAllSpaces` / `FullScreenAuxiliary`).
class OverlayHudAdapter implements OverlayHudPort {
  OverlayHudAdapter({
    this.config,
    OverlayWindowSurface? surface,
    this.platformOverride,
  }) : _injectedSurface = surface;

  final OverlayHudConfig? config;
  final OverlayWindowSurface? _injectedSurface;
  final TargetPlatform? platformOverride;

  OverlayWindowSurface? _surface;
  OverlayHudState? _currentState;
  bool _supported = false;
  bool _visible = false;
  bool _disposed = false;

  /// Attaching the window is asynchronous, so calls run one at a time, in the
  /// order they were made.
  Future<void> _queue = Future<void>.value();

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _queue.then((_) => operation());
    // A failed call is reported to its caller and must not block later ones.
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  TargetPlatform? get _resolvedPlatform {
    if (platformOverride != null) return platformOverride;
    if (Platform.isWindows) return TargetPlatform.windows;
    if (Platform.isMacOS) return TargetPlatform.macOS;
    return null;
  }

  @override
  bool get isVisible => _visible;

  @override
  OverlayHudState? get currentState => _currentState;

  @override
  Future<bool> setup() async {
    if (_disposed) return false;
    final platform = _resolvedPlatform;
    _supported =
        platform == TargetPlatform.windows || platform == TargetPlatform.macOS;
    return _supported;
  }

  @override
  Future<void> show(OverlayHudState state) => _enqueue(() => _show(state));

  Future<void> _show(OverlayHudState state) async {
    if (_disposed || !_supported) return;
    final normalized = _applyConfigDefaults(state).normalized();
    final surface = await _ensureSurface();
    // Disposed while attaching: the queued disposal releases the window.
    if (surface == null || _disposed) return;

    _currentState = normalized;
    final bounds = _resolveBounds(surface, normalized);
    surface.applyPlatformBehavior(normalized);
    surface.setBounds(bounds);
    surface.renderState(normalized, bounds);
    surface.showInactive();
    _visible = true;
  }

  @override
  Future<void> update(OverlayHudState state) =>
      _enqueue(() async => _update(state));

  void _update(OverlayHudState state) {
    if (_disposed || !_supported) return;
    final normalized = _applyConfigDefaults(state).normalized();
    _currentState = normalized;
    if (!_visible) return;

    final surface = _surface;
    if (surface == null || !surface.isAttached) return;
    final bounds = _resolveBounds(surface, normalized);
    surface.applyPlatformBehavior(normalized);
    surface.setBounds(bounds);
    surface.renderState(normalized, bounds);
  }

  @override
  Future<void> setLevel(double? level) =>
      _enqueue(() async => _setLevel(level));

  void _setLevel(double? level) {
    if (_disposed || !_supported) return;
    final current = _currentState;
    if (current == null) return;
    final clamped = clampOverlayUnit(level);
    final updated = current.copyWith(
      level: clamped,
      clearLevel: clamped == null,
    );
    _update(updated);
  }

  @override
  Future<void> hide() => _enqueue(() async => _hide());

  void _hide() {
    if (!_visible) {
      _currentState = null;
      return;
    }
    _visible = false;
    _currentState = null;
    _surface?.hide();
  }

  @override
  Future<void> dispose() {
    if (_disposed) return _queue;
    // Set at once, so nothing queued before this call can show the window.
    _disposed = true;
    return _enqueue(() async => _release());
  }

  void _release() {
    _visible = false;
    _currentState = null;
    _surface?.dispose();
    _surface = null;
  }

  Future<OverlayWindowSurface?> _ensureSurface() async {
    if (_surface != null && _surface!.isAttached) return _surface;
    final surface = _injectedSurface ?? _createDefaultSurface();
    if (surface == null) return null;
    var attached = false;
    try {
      attached = await surface.attach();
    } on Object {
      surface.dispose();
      rethrow;
    }
    if (!attached) {
      surface.dispose();
      return null;
    }
    _surface = surface;
    return surface;
  }

  OverlayWindowSurface? _createDefaultSurface() {
    final platform = _resolvedPlatform;
    return switch (platform) {
      TargetPlatform.windows => NativeApiOverlaySurface(
        styleWindow: configureWindowsOverlayWindow,
      ),
      TargetPlatform.macOS => NativeApiOverlaySurface(
        styleWindow: configureMacosOverlayWindow,
      ),
      _ => null,
    };
  }

  OverlayHudState _applyConfigDefaults(OverlayHudState state) {
    final defaults = config;
    if (defaults == null) return state;
    return state.copyWith(theme: state.theme ?? defaults.defaultTheme);
  }

  Rect _resolveBounds(OverlayWindowSurface surface, OverlayHudState state) {
    final areas = surface.getWorkAreas();
    final workArea = areas.isEmpty ? null : areas.first;
    return computeOverlayBounds(state: state, workArea: workArea);
  }
}
