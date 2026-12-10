import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';

class _RecordingTrayBackend implements TrayIconBackend {
  bool createResult = true;
  bool setMenuResult = true;
  bool created = false;
  bool disposed = false;
  final List<(String assetPath, bool? isTemplate)> setIconCalls = [];
  String? tooltip;
  void Function()? activateCallback;

  @override
  bool create() {
    created = createResult;
    return createResult;
  }

  @override
  void setIcon(String assetPath, {bool? isTemplate}) {
    setIconCalls.add((assetPath, isTemplate));
  }

  @override
  void setTooltip(String? tooltip) {
    this.tooltip = tooltip;
  }

  @override
  bool setMenu({
    required String showLabel,
    required String quitLabel,
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) {
    return setMenuResult;
  }

  @override
  void addActivateListener(void Function() onActivate) {
    activateCallback = onActivate;
  }

  @override
  void dispose() {
    disposed = true;
  }
}

class _StubSingleInstancePort implements SingleInstancePort {
  _StubSingleInstancePort(this.result);

  final bool result;
  String? lastAppId;
  List<String>? lastArguments;

  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) async {
    lastAppId = appId;
    lastArguments = arguments;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacosSingleInstanceAdapter', () {
    const channel = MethodChannel('nimvello_desktop/macos_test');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'returns false on non-macOS platforms without touching lock',
      () async {
        var lockCalled = false;
        final adapter = MacosSingleInstanceAdapter(
          channel: channel,
          isMacOS: () => false,
          requestLock: (_, _) {
            lockCalled = true;
            return true;
          },
        );

        final result = await adapter.ensure(
          appId: 'com.example.app',
          arguments: const ['--flag'],
          onSecondaryLaunch: (_) {},
        );

        expect(result, isFalse);
        expect(lockCalled, isFalse);
      },
    );

    test('returns false when appId is empty', () async {
      var lockCalled = false;
      final adapter = MacosSingleInstanceAdapter(
        channel: channel,
        isMacOS: () => true,
        requestLock: (_, _) {
          lockCalled = true;
          return true;
        },
      );

      final result = await adapter.ensure(
        appId: '',
        arguments: const [],
        onSecondaryLaunch: (_) {},
      );

      expect(result, isFalse);
      expect(lockCalled, isFalse);
    });

    test(
      'primary instance forwards secondary launches and macOS reopen events',
      () async {
        void Function(List<String>)? nativeCallback;
        var removedListenerId = -1;
        var lockReleased = false;

        final adapter = MacosSingleInstanceAdapter(
          channel: channel,
          isMacOS: () => true,
          requestLock: (appId, args) => true,
          addSecondInstanceListener: (cb) {
            nativeCallback = cb;
            return 42;
          },
          removeSecondInstanceListener: (id) => removedListenerId = id,
          releaseLock: () => lockReleased = true,
        );

        final received = <List<String>>[];
        final ok = await adapter.ensure(
          appId: 'com.example.app',
          arguments: const [],
          onSecondaryLaunch: received.add,
        );

        expect(ok, isTrue);

        // Secondary process sends arguments via POSIX socket event.
        nativeCallback!(['--open', 'myapp://item/1']);
        expect(received, [
          ['--open', 'myapp://item/1'],
        ]);

        // macOS Dock reopen / open -a sends onReopen over MethodChannel.
        final codec = const StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(
                const MethodCall('onReopen', {'hasVisibleWindows': false}),
              ),
              (_) {},
            );

        expect(received, [
          ['--open', 'myapp://item/1'],
          <String>[],
        ]);

        await adapter.dispose();
        expect(removedListenerId, 42);
        expect(lockReleased, isTrue);
      },
    );

    test(
      'secondary instance activates running NSRunningApplication and exits',
      () async {
        var removedListenerId = -1;
        var lockReleased = false;
        int? exitedWith;
        final methodCalls = <MethodCall>[];

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              methodCalls.add(call);
              return true;
            });

        final adapter = MacosSingleInstanceAdapter(
          channel: channel,
          isMacOS: () => true,
          requestLock: (appId, args) => false,
          addSecondInstanceListener: (_) => 7,
          removeSecondInstanceListener: (id) => removedListenerId = id,
          releaseLock: () => lockReleased = true,
          exitProcess: (code) => exitedWith = code,
        );

        final ok = await adapter.ensure(
          appId: 'com.example.app',
          arguments: const ['--second'],
          onSecondaryLaunch: (_) {},
        );

        expect(ok, isFalse);
        expect(removedListenerId, 7);
        expect(lockReleased, isFalse);
        expect(exitedWith, 0);
        expect(methodCalls, hasLength(1));
        expect(methodCalls.single.method, 'activateRunningInstance');
        expect(methodCalls.single.arguments, {'appId': 'com.example.app'});
      },
    );

    test(
      'secondary instance still exits cleanly when native plugin is absent',
      () async {
        int? exitedWith;

        final adapter = MacosSingleInstanceAdapter(
          channel: channel,
          isMacOS: () => true,
          requestLock: (appId, args) => false,
          addSecondInstanceListener: (_) => 9,
          removeSecondInstanceListener: (_) {},
          exitProcess: (code) => exitedWith = code,
        );

        final ok = await adapter.ensure(
          appId: 'com.example.app',
          arguments: const [],
          onSecondaryLaunch: (_) {},
        );

        expect(ok, isFalse);
        expect(exitedWith, 0);
      },
    );
  });

  group('SingleInstanceAdapter', () {
    test('routes Windows, macOS, and unsupported Linux cleanly', () async {
      final win = _StubSingleInstancePort(true);
      final mac = _StubSingleInstancePort(true);

      final windowsSelector = SingleInstanceAdapter(
        windows: win,
        macos: mac,
        isWindows: () => true,
        isMacOS: () => false,
      );
      expect(
        await windowsSelector.ensure(
          appId: 'app.win',
          arguments: const ['a'],
          onSecondaryLaunch: (_) {},
        ),
        isTrue,
      );
      expect(win.lastAppId, 'app.win');
      expect(mac.lastAppId, isNull);

      final macSelector = SingleInstanceAdapter(
        windows: _StubSingleInstancePort(true),
        macos: mac,
        isWindows: () => false,
        isMacOS: () => true,
      );
      expect(
        await macSelector.ensure(
          appId: 'app.mac',
          arguments: const ['b'],
          onSecondaryLaunch: (_) {},
        ),
        isTrue,
      );
      expect(mac.lastAppId, 'app.mac');

      final linuxSelector = SingleInstanceAdapter(
        windows: _StubSingleInstancePort(true),
        macos: _StubSingleInstancePort(true),
        isWindows: () => false,
        isMacOS: () => false,
      );
      expect(
        await linuxSelector.ensure(
          appId: 'app.linux',
          arguments: const [],
          onSecondaryLaunch: (_) {},
        ),
        isFalse,
      );
    });
  });

  group('WindowManagerAdapter.setDockIconVisible', () {
    test('no-ops cleanly on non-macOS platforms', () async {
      var called = false;
      final adapter = WindowManagerAdapter(
        isMacOS: () => false,
        setMacosDockIconVisible: (_) {
          called = true;
          return true;
        },
      );

      await adapter.setDockIconVisible(false);
      await adapter.setDockIconVisible(true);
      expect(called, isFalse);
    });

    test('forwards visibility on macOS and throws on failure', () async {
      final calls = <bool>[];
      final adapter = WindowManagerAdapter(
        isMacOS: () => true,
        setMacosDockIconVisible: (visible) {
          calls.add(visible);
          return true;
        },
      );

      await adapter.setDockIconVisible(false);
      await adapter.setDockIconVisible(true);
      expect(calls, [false, true]);

      final failing = WindowManagerAdapter(
        isMacOS: () => true,
        setMacosDockIconVisible: (_) => false,
      );
      await expectLater(
        failing.setDockIconVisible(false),
        throwsUnsupportedError,
      );
    });
  });

  group('TrayManagerAdapter', () {
    test('passes isTemplate during setup and setIcon', () async {
      final backend = _RecordingTrayBackend();
      final adapter = TrayManagerAdapter(backend: backend);

      final ok = await adapter.setup(
        config: const TrayConfig(
          iconAsset: 'assets/tray_template.png',
          tooltip: 'App',
          isTemplate: true,
        ),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      expect(ok, isTrue);
      expect(backend.created, isTrue);
      expect(backend.setIconCalls, [('assets/tray_template.png', true)]);
      expect(backend.tooltip, 'App');

      await adapter.setIcon('assets/tray_active.png');
      await adapter.setIcon('assets/tray_color.png', isTemplate: false);
      expect(backend.setIconCalls, [
        ('assets/tray_template.png', true),
        ('assets/tray_active.png', null),
        ('assets/tray_color.png', false),
      ]);
    });

    test('disposes backend if menu creation fails during setup', () async {
      final backend = _RecordingTrayBackend()..setMenuResult = false;
      final adapter = TrayManagerAdapter(backend: backend);

      final ok = await adapter.setup(
        config: const TrayConfig(iconAsset: 'assets/tray.png'),
        onActivate: () {},
        onShow: () {},
        onQuit: () {},
      );

      expect(ok, isFalse);
      expect(backend.disposed, isTrue);
    });
  });
}
