import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/src/coordinator.dart';
import 'package:nimvello_desktop/src/event.dart';
import 'package:nimvello_desktop/src/ports.dart';
import 'package:nimvello_desktop/src/service.dart';
import 'package:nimvello_desktop/testing.dart';

class _FailingDisplayWindowPort extends FakeWindowPort {
  @override
  Future<List<Rect>> getWorkAreas() async =>
      throw StateError('Display enumeration unavailable');
}

class _FailingCustomTitleBarWindowPort extends FakeWindowPort {
  @override
  Future<void> setTitleBarStyle(TitleBarStyle style) async {
    if (style == TitleBarStyle.customTitleBar) {
      await super.setTitleBarStyle(TitleBarStyle.normal);
      throw UnsupportedError('Custom title bar is not available');
    }
    await super.setTitleBarStyle(style);
  }
}

class _FailingTrayMenuPort extends FakeTrayPort {
  @override
  Future<void> setMenuItems({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    throw StateError('Custom tray menu unavailable');
  }
}

class _ClosingDuringDetachWindowPort extends FakeWindowPort {
  bool? mayClose;

  @override
  Future<void> detach() async {
    mayClose = onCloseRequested!();
    await Future<void>.delayed(Duration.zero);
    await super.detach();
  }
}

void main() {
  late FakeWindowPort window;
  late FakeTrayPort tray;
  late FakeAutoStartPort autoStart;
  late FakeSingleInstancePort singleInstance;
  late FakeLinkPort links;
  late FakePowerPort power;
  late FakeHotkeyPort hotkeys;
  late DateTime clock;

  DesktopCoordinator buildCoordinator({DesktopConfig? config}) {
    return DesktopCoordinator(
      config:
          config ??
          DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            tray: const TrayConfig(iconAsset: 'assets/icon.ico'),
            closeToTray: true,
            protocolSchemes: {'myapp'},
          ),
      window: window,
      tray: tray,
      autoStart: autoStart,
      singleInstance: singleInstance,
      links: links,
      power: power,
      hotkeys: hotkeys,
      now: () => clock,
    );
  }

  setUp(() {
    window = FakeWindowPort();
    tray = FakeTrayPort();
    autoStart = FakeAutoStartPort();
    singleInstance = FakeSingleInstancePort();
    links = FakeLinkPort();
    power = FakePowerPort();
    hotkeys = FakeHotkeyPort();
    clock = DateTime(2024, 1, 1);
  });

  group('initialize', () {
    test('config defaults to normal title bar and visible buttons', () {
      const config = DesktopConfig(appId: 'test', appName: 'Test');
      expect(config.titleBarStyle, TitleBarStyle.normal);
      expect(config.titleBarTheme, isNull);
      expect(config.titleBarFallback, isFalse);
      expect(config.windowButtonVisibility, isTrue);
      expect(config.minimumSize, isNull);
      expect(config.initialSize, isNull);
      expect(config.persistWindowBounds, isTrue);
      expect(config.startHidden, isFalse);
      expect(config.hideDockIconWhenHidden, isFalse);
      const trayConfig = TrayConfig(iconAsset: 'assets/tray.png');
      expect(trayConfig.isTemplate, isFalse);
    });

    test('applies window configuration only when attached', () async {
      const config = DesktopConfig(
        appId: 'test',
        appName: 'Test',
        titleBarStyle: TitleBarStyle.customTitleBar,
        windowButtonVisibility: false,
        minimumSize: Size(400, 300),
        initialSize: Size(800, 600),
      );
      final coordinator = buildCoordinator(config: config);
      await coordinator.initialize();
      expect(window.titleBarStyle, TitleBarStyle.customTitleBar);
      expect(window.windowButtonVisibility, isFalse);
      expect(window.minimumSize, const Size(400, 300));
      expect(window.size, const Size(800, 600));

      window = FakeWindowPort()..supported = false;
      final unsupported = buildCoordinator(config: config);
      await unsupported.initialize();
      expect(window.titleBarStyle, TitleBarStyle.normal);
      expect(window.windowButtonVisibility, isTrue);
      expect(window.minimumSize, isNull);
      expect(window.size, isNull);
    });

    test('updates title bar and buttons at runtime', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.setTitleBarStyle(TitleBarStyle.hidden);
      await coordinator.setWindowButtonVisibility(false);
      expect(window.titleBarStyle, TitleBarStyle.hidden);
      expect(window.windowButtonVisibility, isFalse);
      await coordinator.setTitleBarStyle(TitleBarStyle.normal);
      await coordinator.setWindowButtonVisibility(true);
      expect(window.titleBarStyle, TitleBarStyle.normal);
      expect(window.windowButtonVisibility, isTrue);
    });

    test('applies, updates, and resets the native title bar theme', () async {
      const light = TitleBarTheme(
        background: Color(0xFFF3F3F3),
        foreground: Color(0xFF202020),
        border: Color(0xFFD0D0D0),
      );
      const dark = TitleBarTheme(
        background: Color(0xFF202020),
        foreground: Color(0xFFF3F3F3),
      );
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          titleBarTheme: light,
        ),
      );
      await coordinator.initialize();
      expect(window.titleBarTheme, same(light));
      await coordinator.setTitleBarTheme(dark);
      expect(window.titleBarTheme, same(dark));
      await coordinator.setTitleBarTheme(null);
      expect(window.titleBarTheme, isNull);
      expect(window.titleBarStyle, TitleBarStyle.normal);
      expect(window.windowButtonVisibility, isTrue);
    });

    test('runtime caption updates survive a startup tray menu error', () async {
      tray = _FailingTrayMenuPort();
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          tray: TrayConfig(
            iconAsset: 'assets/tray.ico',
            customItems: [TrayMenuItem(id: 'status', label: 'Status')],
          ),
        ),
      );
      await coordinator.initialize();
      expect(coordinator.capabilities.tray, isTrue);
      expect(coordinator.capabilities.problems, contains('trayMenuItems'));
      const theme = TitleBarTheme(background: Color(0xFF202020));
      await coordinator.setTitleBarTheme(theme);
      expect(window.titleBarTheme, same(theme));
      await coordinator.setTitleBarTheme(null);
      expect(window.titleBarTheme, isNull);
      expect(coordinator.capabilities.problems, contains('trayMenuItems'));
    });

    test(
      'reports unsupported colors and clears the problem on success',
      () async {
        const theme = TitleBarTheme(background: Color(0xFF202020));
        window.titleBarThemeSupported = false;
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'test',
            appName: 'Test',
            titleBarTheme: theme,
          ),
        );
        await coordinator.initialize();
        expect(coordinator.capabilities.window, isTrue);
        expect(coordinator.capabilities.problems, contains('titleBarTheme'));
        expect(window.titleBarTheme, isNull);

        window.titleBarThemeSupported = true;
        await coordinator.setTitleBarTheme(theme);
        expect(
          coordinator.capabilities.problems,
          isNot(contains('titleBarTheme')),
        );
        expect(window.titleBarTheme, same(theme));

        window.titleBarThemeSupported = false;
        await coordinator.setTitleBarTheme(null);
        expect(coordinator.capabilities.problems, contains('titleBarTheme'));
        expect(window.titleBarTheme, same(theme));
      },
    );

    test(
      'keeps native mode on supported platforms even with titleBarFallback',
      () async {
        const theme = TitleBarTheme(background: Color(0xFFF1F3F4));
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'test',
            appName: 'Test',
            titleBarTheme: theme,
            titleBarFallback: true,
          ),
        );
        await coordinator.initialize();
        expect(
          coordinator.capabilities.titleBarCaptionMode,
          TitleBarCaptionMode.native,
        );
        expect(window.titleBarStyle, TitleBarStyle.normal);
        expect(window.titleBarTheme, same(theme));
        expect(coordinator.capabilities.problems, isEmpty);
      },
    );

    test(
      'switches to flutterFallback on unsupported platforms when opted in',
      () async {
        const light = TitleBarTheme(
          background: Color(0xFFF1F3F4),
          foreground: Color(0xFF202124),
          border: Color(0xFFE2E5E9),
        );
        const dark = TitleBarTheme(
          background: Color(0xFF202020),
          foreground: Color(0xFFF3F3F3),
        );
        window.titleBarThemeSupported = false;
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'test',
            appName: 'Test',
            titleBarTheme: light,
            titleBarFallback: true,
          ),
        );
        var notifications = 0;
        coordinator.titleBarListenable.addListener(() => notifications++);

        await coordinator.initialize();
        expect(
          coordinator.capabilities.titleBarCaptionMode,
          TitleBarCaptionMode.flutterFallback,
        );
        expect(window.titleBarStyle, TitleBarStyle.hidden);
        expect(coordinator.titleBarTheme, same(light));
        expect(
          coordinator.capabilities.problems,
          isNot(contains('titleBarTheme')),
        );
        expect(notifications, 1);

        await coordinator.setTitleBarTheme(dark);
        expect(
          coordinator.capabilities.titleBarCaptionMode,
          TitleBarCaptionMode.flutterFallback,
        );
        expect(coordinator.titleBarTheme, same(dark));
        expect(notifications, 2);

        await coordinator.setTitleBarTheme(null);
        expect(
          coordinator.capabilities.titleBarCaptionMode,
          TitleBarCaptionMode.system,
        );
        expect(window.titleBarStyle, TitleBarStyle.normal);
        expect(coordinator.titleBarTheme, isNull);
        expect(notifications, 3);
      },
    );

    test('runtime styles exit and restore the caption fallback', () async {
      const theme = TitleBarTheme(background: Color(0xFF202020));
      window.titleBarThemeSupported = false;
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          titleBarStyle: TitleBarStyle.hidden,
          titleBarTheme: theme,
          titleBarFallback: true,
        ),
      );
      await coordinator.initialize();
      var notifications = 0;
      coordinator.titleBarListenable.addListener(() => notifications++);

      await coordinator.setTitleBarStyle(TitleBarStyle.normal);
      expect(window.titleBarStyle, TitleBarStyle.normal);
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.system,
      );
      expect(notifications, 1);

      await coordinator.setTitleBarTheme(theme);
      expect(window.titleBarStyle, TitleBarStyle.hidden);
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.flutterFallback,
      );
      await coordinator.setTitleBarTheme(null);
      expect(window.titleBarStyle, TitleBarStyle.normal);
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.system,
      );

      await coordinator.setTitleBarStyle(TitleBarStyle.hidden);
      await coordinator.setTitleBarTheme(theme);
      expect(window.titleBarStyle, TitleBarStyle.hidden);
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.flutterFallback,
      );
      await coordinator.setTitleBarTheme(null);
      expect(window.titleBarStyle, TitleBarStyle.hidden);
    });

    test('failed customTitleBar keeps fallback hidden and active', () async {
      const theme = TitleBarTheme(background: Color(0xFF202020));
      window = _FailingCustomTitleBarWindowPort()
        ..titleBarThemeSupported = false;
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          titleBarStyle: TitleBarStyle.hidden,
          titleBarTheme: theme,
          titleBarFallback: true,
        ),
      );
      await coordinator.initialize();
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.flutterFallback,
      );

      await expectLater(
        coordinator.setTitleBarStyle(TitleBarStyle.customTitleBar),
        throwsUnsupportedError,
      );
      expect(window.titleBarStyle, TitleBarStyle.hidden);
      expect(
        coordinator.capabilities.titleBarCaptionMode,
        TitleBarCaptionMode.flutterFallback,
      );
    });

    test('size changes delegate to the fake window', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.setMinimumSize(const Size(320, 240));
      await coordinator.setSize(const Size(640, 480));
      expect(window.minimumSize, const Size(320, 240));
      expect(window.size, const Size(640, 480));
      await window.setMinimumSize(const Size(200, 100));
      await window.setSize(const Size(500, 400));
      expect(window.minimumSize, const Size(200, 100));
      expect(window.size, const Size(500, 400));
    });

    test('fake tracks title bar and button changes', () async {
      await window.setTitleBarStyle(TitleBarStyle.customTitleBar);
      await window.setWindowButtonVisibility(false);
      await window.setDockIconVisible(false);
      expect(window.titleBarStyle, TitleBarStyle.customTitleBar);
      expect(window.windowButtonVisibility, isFalse);
      expect(window.dockIconVisible, isFalse);
    });

    test('setDockIconVisible delegates to window port', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      await coordinator.setDockIconVisible(false);
      expect(window.dockIconVisible, isFalse);

      await coordinator.setDockIconVisible(true);
      expect(window.dockIconVisible, isTrue);
    });

    test(
      'hideDockIconWhenHidden toggles dock visibility on hide and show',
      () async {
        final coordinator = buildCoordinator(
          config: DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            tray: const TrayConfig(iconAsset: 'assets/tray.png'),
            closeToTray: true,
            hideDockIconWhenHidden: true,
          ),
        );
        await coordinator.initialize();
        expect(window.dockIconVisible, isTrue);

        // Close-to-tray hides window and switches dock icon off.
        final mayClose = window.onCloseRequested!();
        expect(mayClose, isFalse);
        await Future<void>.delayed(Duration.zero);
        expect(window.visible, isFalse);
        expect(window.dockIconVisible, isFalse);

        // Restoring from tray restores dock icon before showing.
        tray.onActivate!();
        await Future<void>.delayed(Duration.zero);
        expect(window.visible, isTrue);
        expect(window.dockIconVisible, isTrue);
      },
    );

    test('sets up all ports and reports capabilities', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.capabilities.window, isTrue);
      expect(coordinator.capabilities.tray, isTrue);
      expect(coordinator.capabilities.autoStart, isTrue);
      expect(coordinator.capabilities.singleInstance, isTrue);
      expect(coordinator.capabilities.protocolLinks, isTrue);
      expect(coordinator.capabilities.powerEvents, isTrue);
      expect(coordinator.capabilities.hotkeysAvailable, isTrue);
      expect(coordinator.capabilities.lockEvents, isFalse);
      expect(coordinator.capabilities.problems, isEmpty);
      expect(coordinator.capabilities.hotkeyConflicts, isEmpty);

      expect(window.attached, isTrue);
      expect(tray.ready, isTrue);
      expect(autoStart.ready, isTrue);
      expect(singleInstance.claimed, isTrue);
      expect(power.started, isTrue);
      expect(hotkeys.started, isTrue);
    });

    test('is idempotent', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.initialize();
      expect(coordinator.capabilities.window, isTrue);
    });

    test('degrades gracefully when tray is unsupported', () async {
      tray.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.capabilities.tray, isFalse);
      expect(coordinator.capabilities.window, isTrue);
      expect(coordinator.capabilities.problems, contains('tray'));
    });

    test('degrades gracefully when power is unsupported', () async {
      power.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.capabilities.powerEvents, isFalse);
      expect(coordinator.capabilities.problems, contains('powerEvents'));
    });

    test('startHidden hides window with skipTaskbar when tray is ready and restores on show', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(iconAsset: 'assets/icon.ico'),
          closeToTray: true,
          startHidden: true,
        ),
      );
      await coordinator.initialize();

      expect(coordinator.capabilities.window, isTrue);
      expect(coordinator.capabilities.tray, isTrue);
      expect(window.visible, isFalse);
      expect(window.skipTaskbar, isTrue);

      tray.onActivate!();
      await Future<void>.delayed(Duration.zero);
      expect(window.visible, isTrue);
      expect(window.focused, isTrue);
      expect(window.skipTaskbar, isFalse);
    });

    test('startHidden keeps window visible when tray fails setup', () async {
      tray.supported = false;
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(iconAsset: 'assets/icon.ico'),
          closeToTray: true,
          startHidden: true,
        ),
      );
      await coordinator.initialize();

      expect(coordinator.capabilities.tray, isFalse);
      expect(window.visible, isTrue);
      expect(window.skipTaskbar, isFalse);
    });

    test(
      'startHidden keeps window visible and records problem when tray is null',
      () async {
        final coordinator = buildCoordinator(
          config: const DesktopConfig(
            appId: 'com.test.app',
            appName: 'Test',
            startHidden: true,
          ),
        );
        await coordinator.initialize();

        expect(coordinator.capabilities.tray, isFalse);
        expect(coordinator.capabilities.problems, contains('startHidden'));
        expect(window.visible, isTrue);
        expect(window.skipTaskbar, isFalse);
      },
    );
  });

  group('bounds restoration', () {
    Future<void> restore(WindowBounds saved, {Size? minimumSize}) async {
      final storage = FakeDesktopStoragePort();
      storage.values[DesktopCoordinator.boundsKey] = jsonEncode(saved);
      final coordinator = DesktopCoordinator(
        config: DesktopConfig(
          appId: 'test',
          appName: 'Test',
          minimumSize: minimumSize,
        ),
        window: window,
        storage: storage,
      );
      await coordinator.initialize();
    }

    test('restores saved bounds when display enumeration throws', () async {
      final displayWindow = _FailingDisplayWindowPort();
      const saved = WindowBounds(x: 30, y: 40, width: 900, height: 700);
      final storage = FakeDesktopStoragePort()
        ..values[DesktopCoordinator.boundsKey] = jsonEncode(saved);
      final coordinator = DesktopCoordinator(
        config: const DesktopConfig(appId: 'test', appName: 'Test'),
        window: displayWindow,
        storage: storage,
      );

      await coordinator.initialize();

      expect(displayWindow.currentBounds, saved);
    });

    test(
      'preserves valid bounds on a display with a negative origin',
      () async {
        window.workAreas = const [
          Rect.fromLTWH(-1280, 40, 1280, 760),
          Rect.fromLTWH(0, 0, 1920, 1040),
        ];
        const saved = WindowBounds(x: -980, y: 56, width: 900, height: 700);
        await restore(saved);
        expect(window.currentBounds, saved);
      },
    );

    test('moves a removed display window onto the nearest work area', () async {
      window.workAreas = const [
        Rect.fromLTWH(-1280, 0, 1280, 760),
        Rect.fromLTWH(0, 24, 1440, 876),
      ];
      await restore(const WindowBounds(x: 2200, y: 0, width: 700, height: 500));
      expect(
        window.currentBounds,
        const WindowBounds(x: 740, y: 24, width: 700, height: 500),
      );
    });

    test(
      'fits an oversized window while respecting the configured minimum',
      () async {
        window.workAreas = const [Rect.fromLTWH(0, 30, 1000, 700)];
        await restore(
          const WindowBounds(x: -45, y: 700, width: 1400, height: 320),
          minimumSize: const Size(600, 480),
        );
        expect(
          window.currentBounds,
          const WindowBounds(x: 0, y: 250, width: 1000, height: 480),
        );
        expect(window.minimumSize, const Size(600, 480));
      },
    );

    test('caps the startup minimum on a smaller work area', () async {
      window.workAreas = const [Rect.fromLTWH(0, 0, 640, 480)];
      await restore(
        const WindowBounds(x: 100, y: 100, width: 900, height: 600),
        minimumSize: const Size(800, 550),
      );
      expect(
        window.currentBounds,
        const WindowBounds(x: 0, y: 0, width: 640, height: 480),
      );
      expect(window.minimumSize, const Size(640, 480));
    });

    test('restores saved bounds after applying initial size', () async {
      final storage = FakeDesktopStoragePort();
      storage.values[DesktopCoordinator.boundsKey] =
          '{"x":10,"y":20,"width":900,"height":700}';
      final coordinator = DesktopCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          initialSize: Size(800, 600),
        ),
        window: window,
        storage: storage,
      );
      await coordinator.initialize();
      expect(window.size, const Size(800, 600));
      expect(
        window.currentBounds,
        const WindowBounds(x: 10, y: 20, width: 900, height: 700),
      );
    });

    final cases = <String, String?>{
      'corrupt JSON': '{not json}',
      'wrong JSON shape': '[1,2,3]',
      'missing keys': '{}',
      'partial bounds': '{"x":10,"y":20}',
      'sentinel bounds': '{"x":-32000,"y":-32000,"width":160,"height":28}',
      'degenerate size': '{"x":10,"y":20,"width":0,"height":400}',
      'null storage value': null,
    };

    for (final entry in cases.entries) {
      test('ignores ${entry.key}', () async {
        final storage = FakeDesktopStoragePort();
        if (entry.value != null) {
          storage.values[DesktopCoordinator.boundsKey] = entry.value!;
        }
        final coordinator = DesktopCoordinator(
          config: const DesktopConfig(appId: 'test', appName: 'Test'),
          window: window,
          storage: storage,
        );

        await expectLater(coordinator.initialize(), completes);
        expect(window.attached, isTrue);
        expect(window.currentBounds, isNull);
      });
    }

    test(
      'persistWindowBounds: false skips restoring and saving bounds',
      () async {
        final storage = FakeDesktopStoragePort();
        storage.values[DesktopCoordinator.boundsKey] =
            '{"x":10,"y":20,"width":900,"height":700}';
        final coordinator = DesktopCoordinator(
          config: const DesktopConfig(
            appId: 'test',
            appName: 'Test',
            initialSize: Size(800, 600),
            persistWindowBounds: false,
          ),
          window: window,
          storage: storage,
        );

        await coordinator.initialize();
        expect(window.size, const Size(800, 600));
        expect(window.currentBounds, isNull);

        storage.values.clear();
        window.currentBounds = const WindowBounds(
          x: 50,
          y: 60,
          width: 1000,
          height: 700,
        );
        await coordinator.quit();
        expect(storage.values[DesktopCoordinator.boundsKey], isNull);
      },
    );
  });

  group('compact window', () {
    test('toggleCompactWindow switches to compact size and restores previous normal bounds', () async {
      window.currentBounds = const WindowBounds(
        x: 100,
        y: 120,
        width: 1024,
        height: 768,
      );
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(coordinator.isCompactWindow, isFalse);

      await coordinator.toggleCompactWindow(const Size(320, 480));
      expect(coordinator.isCompactWindow, isTrue);
      expect(window.size, const Size(320, 480));

      window.currentBounds = const WindowBounds(
        x: 100,
        y: 120,
        width: 320,
        height: 480,
      );

      await coordinator.toggleCompactWindow(const Size(320, 480));
      expect(coordinator.isCompactWindow, isFalse);
      expect(
        window.currentBounds,
        const WindowBounds(x: 100, y: 120, width: 1024, height: 768),
      );
    });

    test('toggleCompactWindow falls back to initialSize when normal bounds are null', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'test',
          appName: 'Test',
          initialSize: Size(800, 600),
        ),
      );
      await coordinator.initialize();

      await coordinator.toggleCompactWindow(const Size(320, 480));
      expect(coordinator.isCompactWindow, isTrue);
      expect(window.size, const Size(320, 480));

      await coordinator.toggleCompactWindow(const Size(320, 480));
      expect(coordinator.isCompactWindow, isFalse);
      expect(window.size, const Size(800, 600));
    });

    test(
      'quit while in compact mode saves normal bounds instead of compact size',
      () async {
        final storage = FakeDesktopStoragePort();
        window.currentBounds = const WindowBounds(
          x: 100,
          y: 120,
          width: 1024,
          height: 768,
        );
        final coordinator = DesktopCoordinator(
          config: const DesktopConfig(appId: 'test', appName: 'Test'),
          window: window,
          storage: storage,
        );
        await coordinator.initialize();

        await coordinator.toggleCompactWindow(const Size(320, 480));
        window.currentBounds = const WindowBounds(
          x: 100,
          y: 120,
          width: 320,
          height: 480,
        );

        await coordinator.quit();
        expect(
          storage.values[DesktopCoordinator.boundsKey],
          '{"x":100.0,"y":120.0,"width":1024.0,"height":768.0}',
        );
      },
    );
  });

  group('close-to-tray', () {
    test('a close request during teardown still hides the window', () async {
      final closing = _ClosingDuringDetachWindowPort();
      window = closing;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      await coordinator.dispose();

      expect(closing.mayClose, isFalse);
      expect(closing.visible, isFalse);
      expect(closing.closed, isFalse);
    });

    test('hides window when close-to-tray is on and tray is ready', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      // Simulate a close request
      final mayClose = window.onCloseRequested!();
      expect(mayClose, isFalse);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.closeRequested);
      expect(events[0].data['hidden'], isTrue);
    });

    test('defers close via quit() when close-to-tray is off', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          closeToTray: false,
        ),
      );
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      final mayClose = window.onCloseRequested!();
      expect(mayClose, isFalse);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].data['hidden'], isFalse);
    });

    test('defers close via quit() when tray setup failed', () async {
      tray.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      final mayClose = window.onCloseRequested!();
      expect(mayClose, isFalse);
    });

    test('saves bounds before window destruction on close', () async {
      final storage = FakeDesktopStoragePort();
      window.currentBounds = const WindowBounds(
        x: 10,
        y: 20,
        width: 800,
        height: 600,
      );
      final coordinator = DesktopCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          closeToTray: false,
        ),
        window: window,
        storage: storage,
      );
      await coordinator.initialize();

      // Close request defers to quit(), which awaits _saveBounds().
      final mayClose = window.onCloseRequested!();
      expect(mayClose, isFalse);
      expect(window.closed, isFalse);

      // Let quit() complete — it saves bounds then closes.
      await Future<void>.delayed(Duration.zero);
      expect(storage.values[DesktopCoordinator.boundsKey], isNotNull);
      expect(window.closed, isTrue);
    });

    test('saves bounds before hiding to tray and preserves them if quit returns null bounds', () async {
      final storage = FakeDesktopStoragePort();
      window.currentBounds = const WindowBounds(
        x: 50,
        y: 60,
        width: 900,
        height: 650,
      );
      final coordinator = DesktopCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(iconAsset: 'assets/icon.ico'),
          closeToTray: true,
        ),
        window: window,
        tray: tray,
        storage: storage,
      );
      await coordinator.initialize();

      final mayClose = window.onCloseRequested!();
      expect(mayClose, isFalse);
      await Future<void>.delayed(Duration.zero);

      expect(window.visible, isFalse);
      expect(
        storage.values[DesktopCoordinator.boundsKey],
        '{"x":50.0,"y":60.0,"width":900.0,"height":650.0}',
      );

      // Simulate hidden window returning null bounds on subsequent quit.
      window.currentBounds = null;
      await coordinator.quit();
      expect(
        storage.values[DesktopCoordinator.boundsKey],
        '{"x":50.0,"y":60.0,"width":900.0,"height":650.0}',
      );
    });
  });

  group('quit', () {
    test('always closes, bypassing close-to-tray', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.quit();

      // The next close request from window.close() should return true
      final mayClose = window.onCloseRequested!();
      expect(mayClose, isTrue);
    });
  });

  group('secondary launch', () {
    test('emits secondaryLaunch and shows window', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      singleInstance.onSecondaryLaunch!(['--new-window']);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.secondaryLaunch);
      expect(events[0].arguments, ['--new-window']);
    });

    test('detects protocol link in secondary launch arguments', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      singleInstance.onSecondaryLaunch!(['myapp://open/chat']);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.protocolActivation);
      expect(events[0].uri, Uri.parse('myapp://open/chat'));
    });
  });

  group('links', () {
    test('emits protocolActivation from link stream', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      links.add(Uri.parse('myapp://deep/link'));
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.protocolActivation);
      expect(events[0].uri, Uri.parse('myapp://deep/link'));
    });

    test('delivers initial link from cold start', () async {
      links = FakeLinkPort(initial: Uri.parse('myapp://cold'));
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.protocolActivation);
      expect(events[0].uri, Uri.parse('myapp://cold'));
    });
  });

  group('deduplication', () {
    test('suppresses duplicate link within deduplication window', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      links.add(Uri.parse('myapp://dup'));
      await Future<void>.delayed(Duration.zero);
      links.add(Uri.parse('myapp://dup'));
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
    });

    test('allows same link after deduplication window expires', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      links.add(Uri.parse('myapp://dup'));
      await Future<void>.delayed(Duration.zero);

      clock = clock.add(const Duration(seconds: 3));
      links.add(Uri.parse('myapp://dup'));
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(2));
    });
  });

  group('power events', () {
    test('emits suspending and resumed', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      power.add(PowerSignal.suspending);
      await Future<void>.delayed(Duration.zero);
      power.add(PowerSignal.resumed);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(2));
      expect(events[0].type, DesktopEventType.suspending);
      expect(events[1].type, DesktopEventType.resumed);
    });

    test('reports suspending once per sleep cycle', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      power.add(PowerSignal.suspending);
      await Future<void>.delayed(Duration.zero);
      power.add(PowerSignal.suspending);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
    });

    test('reports resumed once per wake', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      power.add(PowerSignal.suspending);
      await Future<void>.delayed(Duration.zero);
      power.add(PowerSignal.resumed);
      await Future<void>.delayed(Duration.zero);
      power.add(PowerSignal.resumed);
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(2));
    });
  });

  group('notification activation', () {
    test('emits notificationActivation event', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      coordinator.reportNotificationActivation(
        id: 'notif-1',
        data: {'action': 'reply'},
      );
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
      expect(events[0].type, DesktopEventType.notificationActivation);
      expect(events[0].id, 'notif-1');
      expect(events[0].data['action'], 'reply');
    });

    test('deduplicates same notification within window', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);

      coordinator.reportNotificationActivation(id: 'notif-1');
      coordinator.reportNotificationActivation(id: 'notif-1');
      await Future<void>.delayed(Duration.zero);

      expect(events, hasLength(1));
    });
  });

  group('auto-start', () {
    test('setAutoStart and isAutoStartEnabled round-trip', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(await coordinator.isAutoStartEnabled(), isFalse);
      await coordinator.setAutoStart(true);
      expect(await coordinator.isAutoStartEnabled(), isTrue);
      await coordinator.setAutoStart(false);
      expect(await coordinator.isAutoStartEnabled(), isFalse);
    });

    test('setAutoStart throws when unsupported', () async {
      autoStart.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(
        () => coordinator.setAutoStart(true),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });

  group('cold-start buffering', () {
    test('buffers events before first listener', () async {
      links = FakeLinkPort(initial: Uri.parse('myapp://buffered'));
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      // Events emitted during initialize but no listener yet
      final events = <DesktopEvent>[];
      coordinator.events.listen(events.add);
      await Future<void>.delayed(Duration.zero);

      expect(events.any((e) => e.uri == Uri.parse('myapp://buffered')), isTrue);
    });
  });

  group('dispose', () {
    test('stops ports and closes event stream', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.dispose();

      expect(tray.disposed, isTrue);
      expect(window.attached, isFalse);
    });

    test('is idempotent', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.dispose();
      await coordinator.dispose();
    });
  });

  group('launchedByAutoStart', () {
    test('true when launch arguments contain the auto-start flag', () {
      const config = DesktopConfig(
        appId: 'test',
        appName: 'Test',
        launchArguments: ['--autostart'],
      );
      expect(config.launchedByAutoStart, isTrue);
    });

    test('false when no auto-start flag', () {
      const config = DesktopConfig(appId: 'test', appName: 'Test');
      expect(config.launchedByAutoStart, isFalse);
    });
  });

  group('tray updates', () {
    test('setTrayIcon delegates to port and updates template flag', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(iconAsset: 'assets/tray.png', isTemplate: true),
        ),
      );
      await coordinator.initialize();
      expect(tray.iconAsset, 'assets/tray.png');
      expect(tray.isTemplate, isTrue);

      await coordinator.setTrayIcon('assets/new_icon.png');
      expect(tray.iconAsset, 'assets/new_icon.png');
      expect(tray.isTemplate, isTrue);

      await coordinator.setTrayIcon('assets/color_icon.png', isTemplate: false);
      expect(tray.iconAsset, 'assets/color_icon.png');
      expect(tray.isTemplate, isFalse);
    });

    test('setTrayTooltip delegates to port', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      await coordinator.setTrayTooltip('New tooltip');
      expect(tray.tooltip, 'New tooltip');
    });

    test('setTrayMenuItems delegates to port', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      final items = [
        TrayMenuItem(id: 'status', label: 'Online', enabled: false),
        TrayMenuItem(id: 'mute', label: 'Mute', checked: false, onTap: () {}),
      ];
      await coordinator.setTrayMenuItems(items);
      expect(tray.menuItems, hasLength(2));
      expect(tray.menuItems[0].id, 'status');
      expect(tray.menuItems[1].checked, isFalse);
    });

    test('setTrayIcon throws when tray is unavailable', () async {
      tray.supported = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();

      expect(
        () => coordinator.setTrayIcon('assets/icon.ico'),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('setTrayMenuItems throws when tray config is null', () async {
      final coordinator = buildCoordinator(
        config: const DesktopConfig(appId: 'com.test.app', appName: 'Test'),
      );
      await coordinator.initialize();

      expect(
        () => coordinator.setTrayMenuItems([]),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('initial customItems applied during setup', () async {
      final coordinator = buildCoordinator(
        config: DesktopConfig(
          appId: 'com.test.app',
          appName: 'Test',
          tray: TrayConfig(
            iconAsset: 'assets/icon.ico',
            customItems: [TrayMenuItem(id: 'a', label: 'Item A', onTap: () {})],
          ),
          closeToTray: true,
        ),
      );
      await coordinator.initialize();
      expect(tray.menuItems, hasLength(1));
      expect(tray.menuItems[0].id, 'a');
    });
  });
}
