import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:nimvello_desktop/src/adapters/window_adapter.dart';
import 'package:nimvello_desktop/src/ports.dart';
import 'package:nimvello_desktop/src/startup.dart';

class _FakeEventRequest implements nativeapi.EventRequest {
  bool cancelled = false;

  @override
  bool isCancelable = true;

  @override
  bool cancel() {
    cancelled = true;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNativeWindow implements nativeapi.Window {
  @override
  bool isMinimized = false;

  @override
  bool isVisibleInTaskbar = true;

  @override
  bool isVisible = true;

  /// Set to `true` to simulate a platform that ignores the change.
  bool ignoreAlwaysOnTop = false;

  bool _alwaysOnTop = false;

  /// What GTK keeps on the GtkWindow and applies each time it maps it.
  bool gtkKeepAbove = false;

  /// GDK's own flag, which only changes while the window is hidden.
  bool _gdkAbove = false;

  void setGtkKeepAbove(bool above) {
    gtkKeepAbove = above;
    if (!isVisible) _gdkAbove = above;
  }

  /// GTK drops any other above state when it maps a window.
  void map() {
    isVisible = true;
    _gdkAbove = gtkKeepAbove;
    _alwaysOnTop = gtkKeepAbove;
  }

  @override
  bool get isAlwaysOnTop => _alwaysOnTop;

  @override
  set isAlwaysOnTop(bool value) {
    if (!ignoreAlwaysOnTop) _alwaysOnTop = value;
  }

  /// Somebody outside the adapter unpins the window.
  void unpinFromOutside() {
    _alwaysOnTop = false;
    for (final cb in List.of(listeners.values)) {
      cb(
        const nativeapi.WindowPropertyChangedEvent(
          windowId: 1,
          property: nativeapi.WindowProperty.alwaysOnTop,
        ),
      );
    }
  }

  @override
  nativeapi.Rectangle bounds = const nativeapi.Rectangle(
    x: 100,
    y: 120,
    width: 800,
    height: 600,
  );

  int showCalls = 0;
  int showInactiveCalls = 0;
  int focusCalls = 0;
  int hideCalls = 0;
  int restoreCalls = 0;
  int _nextListenerId = 1;
  final Map<
    nativeapi.ListenerId,
    FutureOr<void> Function(nativeapi.WindowEvent)
  >
  listeners = {};
  final List<nativeapi.ListenerId> removedListenerIds = [];

  @override
  void show() {
    showCalls++;
    if (!isVisible) map();
  }

  @override
  void showInactive() {
    showInactiveCalls++;
  }

  @override
  void focus() {
    focusCalls++;
  }

  @override
  void hide() {
    hideCalls++;
    isVisible = false;
    gtkKeepAbove = _gdkAbove;
  }

  final closes = <String>[];

  @override
  bool close() {
    closes.add('close');
    return true;
  }

  @override
  void restore() {
    restoreCalls++;
    isMinimized = false;
  }

  @override
  nativeapi.ListenerId addListener(
    FutureOr<void> Function(nativeapi.WindowEvent) callback,
  ) {
    final id = _nextListenerId++;
    listeners[id] = callback;
    return id;
  }

  @override
  bool removeListener(nativeapi.ListenerId listenerId) {
    removedListenerIds.add(listenerId);
    return listeners.remove(listenerId) != null;
  }

  _FakeEventRequest emitCloseRequested({bool cancelable = true}) {
    final request = _FakeEventRequest()..isCancelable = cancelable;
    for (final cb in List.of(listeners.values)) {
      cb(nativeapi.WindowCloseRequestedEvent(windowId: 1, request: request));
    }
    return request;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowManagerAdapter always on top', () {
    late _FakeNativeWindow nativeWindow;

    Future<WindowManagerAdapter> attached({
      bool windows = false,
      bool linux = false,
      Map<String, String> environment = const {},
    }) async {
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () => nativeWindow,
        isWindows: () => windows,
        isLinux: () => linux,
        environment: environment,
        setGtkKeepAbove: (_, above) => nativeWindow.setGtkKeepAbove(above),
      );
      await adapter.attach(onCloseRequested: () => true);
      return adapter;
    }

    setUp(() => nativeWindow = _FakeNativeWindow());

    test('sets the window and reads it back', () async {
      final adapter = await attached();

      await adapter.setAlwaysOnTop(true);
      expect(nativeWindow.isAlwaysOnTop, isTrue);
      await adapter.setAlwaysOnTop(false);
      expect(nativeWindow.isAlwaysOnTop, isFalse);
    });

    test('throws when the platform ignores the change', () async {
      final adapter = await attached();
      nativeWindow.ignoreAlwaysOnTop = true;

      await expectLater(adapter.setAlwaysOnTop(true), throwsUnsupportedError);
    });

    test('does not read back a hidden Linux window', () async {
      final adapter = await attached(linux: true);
      nativeWindow
        ..isVisible = false
        ..ignoreAlwaysOnTop = true;

      await adapter.setAlwaysOnTop(true);
      nativeWindow.ignoreAlwaysOnTop = false;
      await adapter.show(focus: true);

      expect(nativeWindow.isAlwaysOnTop, isTrue);
    });

    test('a pin set before the first map survives it', () async {
      final adapter = await attached(linux: true);
      nativeWindow.isVisible = false;

      await adapter.setAlwaysOnTop(true);
      nativeWindow.map();

      expect(nativeWindow.isAlwaysOnTop, isTrue);
    });

    for (final throughAdapter in [true, false]) {
      test('an unpin holds through a hide and a show'
          '${throughAdapter ? '' : ' by other code'}', () async {
        final adapter = await attached(linux: true);
        nativeWindow.isVisible = false;
        await adapter.setAlwaysOnTop(true);
        nativeWindow.map();
        await adapter.setAlwaysOnTop(false);

        throughAdapter ? await adapter.hide() : nativeWindow.hide();
        await adapter.show(focus: true);

        expect(nativeWindow.isAlwaysOnTop, isFalse);
      });
    }

    test('an unpin from the window manager gives up the pin', () async {
      final adapter = await attached(linux: true);
      final lost = Completer<void>();
      adapter.onAlwaysOnTopLost = lost.complete;
      await adapter.setAlwaysOnTop(true);

      nativeWindow.unpinFromOutside();
      await lost.future.timeout(const Duration(seconds: 5));
      await adapter.show(focus: true);
      nativeWindow.map();

      expect(nativeWindow.isAlwaysOnTop, isFalse);
    });

    for (final hidden in [true, false]) {
      test('the pin stays when the state is off '
          '${hidden ? 'while hidden' : 'only for a moment'}', () async {
        final adapter = await attached(linux: true);
        var lost = 0;
        adapter.onAlwaysOnTopLost = () => lost++;
        await adapter.setAlwaysOnTop(true);

        nativeWindow.isVisible = !hidden;
        nativeWindow.unpinFromOutside();
        if (!hidden) nativeWindow.isAlwaysOnTop = true;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        nativeWindow.map();

        expect(lost, 0);
        expect(nativeWindow.isAlwaysOnTop, isTrue);
      });
    }

    test('pins again when shown', () async {
      final adapter = await attached();
      await adapter.setAlwaysOnTop(true);
      nativeWindow.isAlwaysOnTop = false;

      await adapter.show(focus: false);

      expect(nativeWindow.isAlwaysOnTop, isTrue);
    });

    for (final windows in [true, false]) {
      test('an unpin from outside is '
          '${windows ? 'undone on Windows' : 'left alone on macOS'}', () async {
        final adapter = await attached(windows: windows);
        await adapter.setAlwaysOnTop(true);

        nativeWindow.unpinFromOutside();

        expect(nativeWindow.isAlwaysOnTop, windows);
      });
    }

    test('does not pin a window that the user did not pin', () async {
      final adapter = await attached(windows: true);
      await adapter.setAlwaysOnTop(true);
      await adapter.setAlwaysOnTop(false);

      nativeWindow.unpinFromOutside();
      await adapter.show(focus: true);

      expect(nativeWindow.isAlwaysOnTop, isFalse);
    });

    test('is not supported on Wayland', () async {
      Future<bool> supported(Map<String, String> environment) async =>
          (await attached(
            linux: true,
            environment: environment,
          )).supportsAlwaysOnTop;

      expect(await supported({'WAYLAND_DISPLAY': 'wayland-0'}), isFalse);
      expect(
        await supported({'WAYLAND_DISPLAY': 'wayland-0', 'GDK_BACKEND': 'x11'}),
        isTrue,
      );
      expect(await supported({}), isTrue);
    });
  });

  group('WindowManagerAdapter.attach', () {
    test('retries until native window becomes available', () async {
      final nativeWindow = _FakeNativeWindow();
      var attempts = 0;
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () {
          attempts++;
          return attempts >= 3 ? nativeWindow : null;
        },
        attachMaxAttempts: 5,
        attachRetryDelay: const Duration(milliseconds: 1),
      );

      final attached = await adapter.attach(onCloseRequested: () => false);
      expect(attached, isTrue);
      expect(attempts, 3);
      expect(nativeWindow.listeners, hasLength(1));

      final request = nativeWindow.emitCloseRequested();
      expect(request.cancelled, isTrue);
    });

    for (final windows in [true, false]) {
      test('a close that cannot be refused is '
          '${windows ? 'ignored on Windows' : 'reported elsewhere'}', () async {
        var asked = 0;
        final nativeWindow = _FakeNativeWindow();
        final adapter = WindowManagerAdapter(
          getCurrentWindow: () => nativeWindow,
          isWindows: () => windows,
        );
        await adapter.attach(
          onCloseRequested: () {
            asked++;
            return false;
          },
        );

        nativeWindow.emitCloseRequested(cancelable: false);

        expect(asked, windows ? 0 : 1);
      });
    }

    test('holds a forced close on Windows until the app closes', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel(DesktopStartup.channelName);
      final nativeWindow = _FakeNativeWindow();
      messenger.setMockMethodCallHandler(channel, (call) async {
        nativeWindow.closes.add('${call.method} ${call.arguments}');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var forced = 0;
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () => nativeWindow,
        isWindows: () => true,
      )..onForcedClose = () => forced++;
      await adapter.attach(onCloseRequested: () => false);

      await messenger.handlePlatformMessage(
        '${DesktopStartup.channelName}/close',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('closeRequested'),
        ),
        (_) {},
      );
      expect(forced, 1);

      await adapter.close();
      expect(nativeWindow.closes, [
        'holdClose true',
        'holdClose false',
        'close',
      ]);
      await adapter.detach();
    });

    test('returns false after exhausting retry attempts', () async {
      var attempts = 0;
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () {
          attempts++;
          return null;
        },
        attachMaxAttempts: 3,
        attachRetryDelay: const Duration(milliseconds: 1),
      );

      final attached = await adapter.attach(onCloseRequested: () => true);
      expect(attached, isFalse);
      expect(attempts, 3);
    });

    test('aborts attach if detach is called mid-retry', () async {
      final nativeWindow = _FakeNativeWindow();
      var attempts = 0;
      late final WindowManagerAdapter adapter;
      adapter = WindowManagerAdapter(
        getCurrentWindow: () {
          attempts++;
          if (attempts == 1) {
            unawaited(adapter.detach());
          }
          return attempts >= 2 ? nativeWindow : null;
        },
        attachMaxAttempts: 4,
        attachRetryDelay: const Duration(milliseconds: 1),
      );

      final attached = await adapter.attach(onCloseRequested: () => true);
      expect(attached, isFalse);
      expect(nativeWindow.listeners, isEmpty);
    });
  });

  group('WindowManagerAdapter bounds guards', () {
    late _FakeNativeWindow nativeWindow;
    late WindowManagerAdapter adapter;

    setUp(() async {
      nativeWindow = _FakeNativeWindow();
      adapter = WindowManagerAdapter(getCurrentWindow: () => nativeWindow);
      await adapter.attach(onCloseRequested: () => true);
    });

    test('getBounds returns valid bounds including negative multi-monitor coordinates', () async {
      nativeWindow.bounds = const nativeapi.Rectangle(
        x: -1280,
        y: 40,
        width: 1024,
        height: 768,
      );
      expect(
        await adapter.getBounds(),
        const WindowBounds(x: -1280, y: 40, width: 1024, height: 768),
      );
    });

    test('getBounds returns null when minimized', () async {
      nativeWindow.isMinimized = true;
      expect(await adapter.getBounds(), isNull);
    });

    test(
      'getBounds returns null for sentinel, non-finite, or degenerate bounds',
      () async {
        final invalidCases = [
          const nativeapi.Rectangle(
            x: -32000,
            y: -32000,
            width: 160,
            height: 28,
          ),
          const nativeapi.Rectangle(x: -32001, y: 100, width: 800, height: 600),
          const nativeapi.Rectangle(
            x: double.nan,
            y: 100,
            width: 800,
            height: 600,
          ),
          const nativeapi.Rectangle(
            x: 100,
            y: double.infinity,
            width: 800,
            height: 600,
          ),
          const nativeapi.Rectangle(x: 100, y: 100, width: 0, height: 600),
          const nativeapi.Rectangle(x: 100, y: 100, width: 800, height: -10),
        ];

        for (final rect in invalidCases) {
          nativeWindow.bounds = rect;
          expect(await adapter.getBounds(), isNull);
        }
      },
    );

    test('setBounds ignores minimized windows and invalid bounds', () async {
      const initial = nativeapi.Rectangle(
        x: 50,
        y: 60,
        width: 800,
        height: 600,
      );
      nativeWindow.bounds = initial;

      nativeWindow.isMinimized = true;
      await adapter.setBounds(
        const WindowBounds(x: 10, y: 20, width: 900, height: 700),
      );
      expect(nativeWindow.bounds.x, 50);

      nativeWindow.isMinimized = false;
      for (final bad in const [
        WindowBounds(x: -32000, y: -32000, width: 800, height: 600),
        WindowBounds(x: double.nan, y: 20, width: 800, height: 600),
        WindowBounds(x: 10, y: 20, width: 0, height: 600),
        WindowBounds(x: 10, y: 20, width: 800, height: -1),
      ]) {
        await adapter.setBounds(bad);
        expect(nativeWindow.bounds.x, 50);
        expect(nativeWindow.bounds.width, 800);
      }

      await adapter.setBounds(
        const WindowBounds(x: 10, y: 20, width: 900, height: 700),
      );
      expect(nativeWindow.bounds.x, 10);
      expect(nativeWindow.bounds.y, 20);
      expect(nativeWindow.bounds.width, 900);
      expect(nativeWindow.bounds.height, 700);
    });
  });

  group('WindowManagerAdapter show and hide', () {
    test('hide(skipTaskbar: true) skips taskbar and show() restores minimized and un-skips taskbar', () async {
      final nativeWindow = _FakeNativeWindow();
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () => nativeWindow,
      );
      await adapter.attach(onCloseRequested: () => true);

      await adapter.hide(skipTaskbar: true);
      expect(nativeWindow.isVisibleInTaskbar, isFalse);
      expect(nativeWindow.hideCalls, 1);

      nativeWindow.isMinimized = true;
      await adapter.show(focus: true);
      expect(nativeWindow.restoreCalls, 1);
      expect(nativeWindow.isMinimized, isFalse);
      expect(nativeWindow.isVisibleInTaskbar, isTrue);
      expect(nativeWindow.showCalls, 1);
      expect(nativeWindow.focusCalls, 1);
    });

    test('show(focus: false) restores minimized window, un-skips taskbar, and calls showInactive', () async {
      final nativeWindow = _FakeNativeWindow()
        ..isMinimized = true
        ..isVisibleInTaskbar = false;
      final adapter = WindowManagerAdapter(
        getCurrentWindow: () => nativeWindow,
      );
      await adapter.attach(onCloseRequested: () => true);

      await adapter.show(focus: false);
      expect(nativeWindow.restoreCalls, 1);
      expect(nativeWindow.isVisibleInTaskbar, isTrue);
      expect(nativeWindow.showInactiveCalls, 1);
      expect(nativeWindow.focusCalls, 0);
    });
  });
}
