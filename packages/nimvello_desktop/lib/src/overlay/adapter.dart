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
  Future<void> show(OverlayHudState state) async {
    if (_disposed || !_supported) return;
    final normalized = _applyConfigDefaults(state).normalized();
    final surface = await _ensureSurface();
    if (surface == null) return;

    _currentState = normalized;
    final bounds = _resolveBounds(surface, normalized);
    surface.applyPlatformBehavior(normalized);
    surface.setBounds(bounds);
    surface.renderState(normalized, bounds);
    surface.showInactive();
    _visible = true;
  }

  @override
  Future<void> update(OverlayHudState state) async {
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
  Future<void> setLevel(double? level) async {
    if (_disposed || !_supported) return;
    final current = _currentState;
    if (current == null) return;
    final clamped = clampOverlayUnit(level);
    final updated = current.copyWith(
      level: clamped,
      clearLevel: clamped == null,
    );
    await update(updated);
  }

  @override
  Future<void> hide() async {
    if (!_visible) {
      _currentState = null;
      return;
    }
    _visible = false;
    _currentState = null;
    _surface?.hide();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _visible = false;
    _currentState = null;
    _surface?.dispose();
    _surface = null;
  }

  Future<OverlayWindowSurface?> _ensureSurface() async {
    if (_surface != null && _surface!.isAttached) return _surface;
    final surface = _injectedSurface ?? _createDefaultSurface();
    if (surface == null) return null;
    final attached = await surface.attach();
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
