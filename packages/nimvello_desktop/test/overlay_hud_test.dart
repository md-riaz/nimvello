import 'dart:ui';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/src/overlay/macos.dart';
import 'package:nimvello_desktop/src/overlay/surface.dart';
import 'package:nimvello_desktop/src/overlay/windows.dart';
import 'package:win32/win32.dart' as win32;

class _FakeOverlayWindowSurface implements OverlayWindowSurface {
  bool attachSupported = true;
  bool attached = false;
  bool visible = false;
  bool disposed = false;
  int attachCalls = 0;
  int showInactiveCalls = 0;
  int focusCalls = 0;
  int hideCalls = 0;
  int renderCalls = 0;
  int platformBehaviorCalls = 0;
  List<Rect> workAreas = const [Rect.fromLTWH(0, 0, 1920, 1040)];
  Rect? lastBounds;
  OverlayHudState? lastRenderedState;
  OverlayHudState? lastBehaviorState;

  @override
  bool get isAttached => attached && !disposed;

  @override
  Future<bool> attach() async {
    attachCalls++;
    if (!attachSupported) return false;
    attached = true;
    return true;
  }

  @override
  List<Rect> getWorkAreas() => workAreas;

  @override
  void setBounds(Rect bounds) {
    lastBounds = bounds;
  }

  @override
  void applyPlatformBehavior(OverlayHudState state) {
    platformBehaviorCalls++;
    lastBehaviorState = state;
  }

  @override
  void renderState(OverlayHudState state, Rect bounds) {
    renderCalls++;
    lastRenderedState = state;
    lastBounds = bounds;
  }

  @override
  void showInactive() {
    showInactiveCalls++;
    visible = true;
  }

  @override
  void hide() {
    hideCalls++;
    visible = false;
  }

  @override
  void dispose() {
    disposed = true;
    attached = false;
    visible = false;
  }
}

class _FakeWin32OverlayApi implements Win32OverlayApi {
  int style = win32.WS_EX_APPWINDOW;
  int? lastAlphaByte;
  int topmostCalls = 0;
  int setStyleCalls = 0;

  @override
  int getExtendedStyle(int hwnd) => style;

  @override
  void setExtendedStyle(int hwnd, int style) {
    setStyleCalls++;
    this.style = style;
  }

  @override
  void setLayeredWindowAttributes(int hwnd, int alphaByte) {
    lastAlphaByte = alphaByte;
  }

  @override
  void setTopmostNoActivate(int hwnd) {
    topmostCalls++;
  }
}

class _RecordingMacosPanelTarget implements MacosPanelTarget {
  bool? frameless;
  bool? focusable;
  bool? nonActivating;
  bool? alwaysOnTop;
  bool? visibleOnAllWorkspaces;
  bool? visibleOnFullScreen;
  bool? visibleInTaskbar;
  bool? hasShadow;
  bool? hudVisualEffect;
  bool? ignoreMouseEvents;
  double? opacity;

  @override
  void setFrameless(bool frameless) => this.frameless = frameless;

  @override
  void setFocusable(bool focusable) => this.focusable = focusable;

  @override
  void setNonActivating(bool nonActivating) =>
      this.nonActivating = nonActivating;

  @override
  void setAlwaysOnTop(bool alwaysOnTop) => this.alwaysOnTop = alwaysOnTop;

  @override
  void setVisibleOnAllWorkspaces(bool visibleOnAllWorkspaces) =>
      this.visibleOnAllWorkspaces = visibleOnAllWorkspaces;

  @override
  void setVisibleOnFullScreen(bool visibleOnFullScreen) =>
      this.visibleOnFullScreen = visibleOnFullScreen;

  @override
  void setVisibleInTaskbar(bool visibleInTaskbar) =>
      this.visibleInTaskbar = visibleInTaskbar;

  @override
  void setHasShadow(bool hasShadow) => this.hasShadow = hasShadow;

  @override
  void setHudVisualEffect(bool enabled) => hudVisualEffect = enabled;

  @override
  void setIgnoreMouseEvents(bool ignoreMouseEvents) =>
      this.ignoreMouseEvents = ignoreMouseEvents;

  @override
  void setOpacity(double opacity) => this.opacity = opacity;
}

class _ThrowingOverlayPort extends FakeOverlayHudPort {
  @override
  Future<bool> setup() async => throw StateError('Overlay init failed');
}

void main() {
  group('OverlayHudState and unit clamping', () {
    test('clampOverlayUnit clamps out-of-range and non-finite values', () {
      expect(clampOverlayUnit(null), isNull);
      expect(clampOverlayUnit(-0.5), 0.0);
      expect(clampOverlayUnit(0.0), 0.0);
      expect(clampOverlayUnit(0.42), 0.42);
      expect(clampOverlayUnit(1.0), 1.0);
      expect(clampOverlayUnit(1.8), 1.0);
      expect(clampOverlayUnit(double.nan), 0.0);
      expect(clampOverlayUnit(double.infinity), 1.0);
      expect(clampOverlayUnit(double.negativeInfinity), 0.0);
    });

    test('normalized() clamps level and progress and keeps values valid', () {
      const raw = OverlayHudState(
        status: 'Syncing',
        detail: 'Step 2 of 4',
        mode: OverlayHudMode.progress,
        level: 1.4,
        progress: -0.2,
      );
      final normalized = raw.normalized();
      expect(normalized.level, 1.0);
      expect(normalized.progress, 0.0);
      expect(normalized.effectiveMeterValue, 1.0);
    });

    test('OverlayHudConfig creates seeded states with optional overrides', () {
      const theme = OverlayHudTheme(opacity: 0.85);
      const config = OverlayHudConfig(
        defaultAnchor: OverlayHudAnchor.topRight,
        defaultMargin: Offset(16, 12),
        defaultSize: Size(280, 52),
        defaultClickThrough: false,
        defaultTheme: theme,
      );
      final state = config.createState(
        status: 'Running',
        mode: OverlayHudMode.busy,
      );
      expect(state.status, 'Running');
      expect(state.mode, OverlayHudMode.busy);
      expect(state.anchor, OverlayHudAnchor.topRight);
      expect(state.margin, const Offset(16, 12));
      expect(state.size, const Size(280, 52));
      expect(state.clickThrough, isFalse);
      expect(state.theme, theme);
    });
  });

  group('computeOverlayBounds', () {
    const workArea = Rect.fromLTWH(-1920, 0, 1920, 1040);
    const size = Size(200, 50);
    const margin = Offset(20, 30);

    test(
      'positions all 9 anchors cleanly including negative monitor origin',
      () {
        Rect boundsFor(OverlayHudAnchor anchor) => computeOverlayBounds(
          state: OverlayHudState(anchor: anchor, margin: margin, size: size),
          workArea: workArea,
        );

        expect(
          boundsFor(OverlayHudAnchor.topLeft),
          const Rect.fromLTWH(-1900, 30, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.topCenter),
          const Rect.fromLTWH(-1060, 30, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.topRight),
          const Rect.fromLTWH(-220, 30, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.centerLeft),
          const Rect.fromLTWH(-1900, 495, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.center),
          const Rect.fromLTWH(-1060, 495, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.centerRight),
          const Rect.fromLTWH(-220, 495, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.bottomLeft),
          const Rect.fromLTWH(-1900, 960, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.bottomCenter),
          const Rect.fromLTWH(-1060, 960, 200, 50),
        );
        expect(
          boundsFor(OverlayHudAnchor.bottomRight),
          const Rect.fromLTWH(-220, 960, 200, 50),
        );
      },
    );

    test('explicit position overrides anchor and clamps inside workArea', () {
      final bounds = computeOverlayBounds(
        state: const OverlayHudState(
          position: Offset(-5000, 5000),
          size: Size(200, 50),
        ),
        workArea: workArea,
      );
      expect(bounds, const Rect.fromLTWH(-1920, 990, 200, 50));
    });
  });

  group('Windows overlay style contract', () {
    test('enforces WS_EX_NOACTIVATE, WS_EX_TOPMOST, WS_EX_LAYERED, WS_EX_TOOLWINDOW', () {
      final clickThroughStyle = computeWindowsOverlayExStyle(
        win32.WS_EX_APPWINDOW,
        clickThrough: true,
      );
      expect(clickThroughStyle & win32.WS_EX_NOACTIVATE, isNonZero);
      expect(clickThroughStyle & win32.WS_EX_TOPMOST, isNonZero);
      expect(clickThroughStyle & win32.WS_EX_LAYERED, isNonZero);
      expect(clickThroughStyle & win32.WS_EX_TOOLWINDOW, isNonZero);
      expect(clickThroughStyle & win32.WS_EX_TRANSPARENT, isNonZero);
      expect(clickThroughStyle & win32.WS_EX_APPWINDOW, isZero);

      final interactiveStyle = computeWindowsOverlayExStyle(
        clickThroughStyle,
        clickThrough: false,
      );
      expect(interactiveStyle & win32.WS_EX_TRANSPARENT, isZero);
      expect(interactiveStyle & win32.WS_EX_NOACTIVATE, isNonZero);
      expect(interactiveStyle & win32.WS_EX_TOPMOST, isNonZero);
    });

    test(
      'applyWindowsOverlayStyles always sets layered alpha even at opacity 1.0',
      () {
        final api = _FakeWin32OverlayApi();
        applyWindowsOverlayStyles(
          hwnd: 0x1234,
          clickThrough: true,
          opacity: 1.0,
          api: api,
        );
        expect(api.setStyleCalls, 1);
        expect(api.lastAlphaByte, 255);
        expect(api.topmostCalls, 1);
        expect(api.style & win32.WS_EX_NOACTIVATE, isNonZero);
        expect(api.style & win32.WS_EX_TOPMOST, isNonZero);
        expect(api.style & win32.WS_EX_LAYERED, isNonZero);
      },
    );
  });

  group('macOS NSPanel overlay contract', () {
    test('configures non-activating floating panel across all spaces and fullscreen', () {
      final target = _RecordingMacosPanelTarget();
      const spec = MacosOverlayPanelSpec();
      expect(spec.nonActivatingPanel, isTrue);
      expect(spec.floatingWindowLevel, isTrue);
      expect(spec.canJoinAllSpaces, isTrue);
      expect(spec.fullScreenAuxiliary, isTrue);
      expect(spec.hidesOnDeactivate, isFalse);
      expect(spec.canBecomeKeyWindow, isFalse);
      expect(spec.canBecomeMainWindow, isFalse);

      applyMacosOverlayPanel(
        target,
        state: const OverlayHudState(
          status: 'Active',
          clickThrough: true,
          theme: OverlayHudTheme(opacity: 0.9),
        ),
        spec: spec,
      );

      expect(target.frameless, isTrue);
      expect(target.focusable, isFalse);
      expect(target.nonActivating, isTrue);
      expect(target.alwaysOnTop, isTrue);
      expect(target.visibleOnAllWorkspaces, isTrue);
      expect(target.visibleOnFullScreen, isTrue);
      expect(target.visibleInTaskbar, isFalse);
      expect(target.hasShadow, isTrue);
      expect(target.hudVisualEffect, isTrue);
      expect(target.ignoreMouseEvents, isTrue);
      expect(target.opacity, 0.9);
    });
  });

  group('OverlayHudAdapter lifecycle and focus-non-stealing', () {
    test('setup succeeds on Windows and macOS and declines Linux', () async {
      expect(
        await OverlayHudAdapter(
          platformOverride: TargetPlatform.windows,
          surface: _FakeOverlayWindowSurface(),
        ).setup(),
        isTrue,
      );
      expect(
        await OverlayHudAdapter(
          platformOverride: TargetPlatform.macOS,
          surface: _FakeOverlayWindowSurface(),
        ).setup(),
        isTrue,
      );
      expect(
        await OverlayHudAdapter(
          platformOverride: TargetPlatform.linux,
          surface: _FakeOverlayWindowSurface(),
        ).setup(),
        isFalse,
      );
    });

    test('show/update/level/hide lifecycle uses showInactive and never focuses', () async {
      final surface = _FakeOverlayWindowSurface();
      final adapter = OverlayHudAdapter(
        platformOverride: TargetPlatform.windows,
        surface: surface,
      );

      expect(await adapter.setup(), isTrue);
      expect(surface.attachCalls, 0);
      expect(adapter.isVisible, isFalse);

      await adapter.show(
        const OverlayHudState(
          status: 'Working',
          mode: OverlayHudMode.active,
          level: 0.3,
        ),
      );
      expect(surface.attachCalls, 1);
      expect(surface.showInactiveCalls, 1);
      expect(surface.focusCalls, 0);
      expect(adapter.isVisible, isTrue);
      expect(adapter.currentState?.level, 0.3);

      await adapter.setLevel(1.5);
      expect(adapter.currentState?.level, 1.0);
      expect(surface.renderCalls, 2);
      expect(surface.focusCalls, 0);

      await adapter.update(
        const OverlayHudState(
          status: 'Done',
          mode: OverlayHudMode.success,
          progress: 1.0,
        ),
      );
      expect(adapter.currentState?.status, 'Done');
      expect(surface.renderCalls, 3);
      expect(surface.focusCalls, 0);

      await adapter.hide();
      expect(adapter.isVisible, isFalse);
      expect(adapter.currentState, isNull);
      expect(surface.hideCalls, 1);

      // Updating while hidden stores state without making the overlay visible.
      await adapter.update(const OverlayHudState(status: 'Queued'));
      expect(adapter.isVisible, isFalse);
      expect(adapter.currentState?.status, 'Queued');
      expect(surface.showInactiveCalls, 1);

      await adapter.dispose();
      expect(surface.disposed, isTrue);
    });
  });

  group('DesktopCoordinator overlay integration', () {
    late FakeWindowPort window;
    late FakeTrayPort tray;
    late FakeAutoStartPort autoStart;
    late FakeSingleInstancePort singleInstance;
    late FakeLinkPort links;
    late FakePowerPort power;
    late FakeOverlayHudPort overlay;

    DesktopCoordinator buildCoordinator({OverlayHudPort? overlayOverride}) {
      return DesktopCoordinator(
        config: const DesktopConfig(appId: 'com.test.app', appName: 'Test'),
        window: window,
        tray: tray,
        autoStart: autoStart,
        singleInstance: singleInstance,
        links: links,
        power: power,
        overlay: overlayOverride ?? overlay,
      );
    }

    setUp(() {
      window = FakeWindowPort();
      tray = FakeTrayPort();
      autoStart = FakeAutoStartPort();
      singleInstance = FakeSingleInstancePort();
      links = FakeLinkPort();
      power = FakePowerPort();
      overlay = FakeOverlayHudPort();
    });

    test('reports capability and executes show/update/level/hide without stealing focus', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.capabilities.overlay, isTrue);
      expect(coordinator.isOverlayVisible, isFalse);
      expect(window.focused, isTrue);

      // Simulate main window losing focus to an external foreground app.
      await window.hide();
      expect(window.focused, isFalse);

      await coordinator.showOverlay(
        const OverlayHudState(
          status: 'Active',
          mode: OverlayHudMode.active,
          level: 0.25,
        ),
      );
      expect(coordinator.isOverlayVisible, isTrue);
      expect(coordinator.overlayState?.status, 'Active');
      expect(overlay.showCount, 1);
      expect(overlay.stoleFocus, isFalse);
      expect(window.focused, isFalse);

      await coordinator.setOverlayLevel(0.85);
      expect(coordinator.overlayState?.level, 0.85);
      expect(overlay.setLevelCount, 1);
      expect(overlay.stoleFocus, isFalse);
      expect(window.focused, isFalse);

      await coordinator.updateOverlay(
        const OverlayHudState(
          status: 'Complete',
          mode: OverlayHudMode.success,
          progress: 1.0,
        ),
      );
      expect(coordinator.overlayState?.status, 'Complete');
      expect(overlay.updateCount, 1);
      expect(overlay.stoleFocus, isFalse);

      await coordinator.hideOverlay();
      expect(coordinator.isOverlayVisible, isFalse);
      expect(coordinator.overlayState, isNull);
      expect(overlay.hideCount, 1);

      await coordinator.dispose();
      expect(overlay.disposed, isTrue);
    });

    test('degrades gracefully when overlay is unsupported or fails', () async {
      overlay.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.capabilities.overlay, isFalse);
      expect(coordinator.capabilities.problems, contains('overlay'));
      expect(
        () => coordinator.showOverlay(const OverlayHudState(status: 'Test')),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => coordinator.updateOverlay(const OverlayHudState(status: 'Test')),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        () => coordinator.setOverlayLevel(0.5),
        throwsA(isA<UnsupportedError>()),
      );
      await coordinator.hideOverlay();

      final failing = buildCoordinator(overlayOverride: _ThrowingOverlayPort());
      await failing.initialize();
      expect(failing.capabilities.overlay, isFalse);
      expect(
        failing.capabilities.problems['overlay'],
        contains('Overlay init failed'),
      );
    });
  });
}
