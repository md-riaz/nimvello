import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = MethodChannel(DesktopStartup.channelName);
  late List<MethodCall> calls;

  /// Answers like the native plugin of a runner.
  void useRunner(Object? Function(MethodCall call) answer) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer(call);
    });
  }

  Future<void> launch(Object? arguments) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('onSecondaryLaunch', arguments)),
    null,
  );

  setUp(() => calls = []);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
  });

  group('DesktopStartup', () {
    test('sends stages by their native index', () async {
      useRunner((_) => null);
      for (final stage in StartupStage.values) {
        await const DesktopStartup().setStage(stage);
      }
      expect(calls.map((call) => call.method).toSet(), {'setStage'});
      expect(calls.map((call) => call.arguments), [0, 1, 2, 3]);
    });

    test('stages match the texts of the native startup window', () {
      final header = File('windows/include/nimvello_desktop/startup.h');
      final entry = RegExp(r'^\s+kNimvelloText(\w+)( = 0)?,', multiLine: true);
      final texts = [
        for (final match in entry.allMatches(header.readAsStringSync()))
          match.group(1)!.toLowerCase(),
      ];
      final stages = [
        for (final stage in StartupStage.values) stage.name.toLowerCase(),
      ];
      expect(texts.take(stages.length), stages);
    });

    test('forwards the other calls', () async {
      useRunner((call) => call.method == 'isHidden' ? true : null);
      const startup = DesktopStartup();
      await startup.reportFailure();
      await startup.setStartHidden(true);
      expect(await startup.isHidden(), isTrue);
      expect(calls.map((call) => call.method), [
        'reportFailure',
        'setStartHidden',
        'isHidden',
      ]);
      expect(calls[1].arguments, isTrue);
    });

    test('does nothing without a native plugin', () async {
      const startup = DesktopStartup();
      await startup.setStage(StartupStage.loadingData);
      await startup.reportFailure();
      await startup.setStartHidden(true);
      expect(await startup.isHidden(), isFalse);
    });
  });

  group('WindowsSingleInstanceAdapter', () {
    late List<String> claimedWithoutRunner;

    WindowsSingleInstanceAdapter adapter({bool isWindows = true}) =>
        WindowsSingleInstanceAdapter(
          isWindows: () => isWindows,
          claimWithoutRunner: (appId, arguments, onSecondaryLaunch) async {
            claimedWithoutRunner.add(appId);
          },
        );

    setUp(() => claimedWithoutRunner = []);

    test('uses the claim of the runner', () async {
      useRunner((_) => true);
      final launches = <List<String>>[];
      final claimed = await adapter().ensure(
        appId: 'test.app',
        arguments: const [],
        onSecondaryLaunch: launches.add,
      );

      expect(claimed, isTrue);
      expect(calls.single.method, 'claimInstance');
      expect(calls.single.arguments, 'test.app');
      expect(claimedWithoutRunner, isEmpty);

      await launch(['--open', 'ফাইল.txt']);
      await launch(<String>[]);
      expect(launches, [
        ['--open', 'ফাইল.txt'],
        <String>[],
      ]);
    });

    test('claims by itself when the runner has no claim', () async {
      useRunner((_) => false);
      final launches = <List<String>>[];
      final claimed = await adapter().ensure(
        appId: 'test.app',
        arguments: const [],
        onSecondaryLaunch: launches.add,
      );

      expect(claimed, isTrue);
      expect(claimedWithoutRunner, ['test.app']);
      await launch(['ignored']);
      expect(launches, isEmpty);
    });

    test('claims by itself without a native plugin', () async {
      final claimed = await adapter().ensure(
        appId: 'test.app',
        arguments: const [],
        onSecondaryLaunch: (_) {},
      );
      expect(claimed, isTrue);
      expect(claimedWithoutRunner, ['test.app']);
    });

    test('is unsupported elsewhere', () async {
      final claimed = await adapter(isWindows: false).ensure(
        appId: 'test.app',
        arguments: const [],
        onSecondaryLaunch: (_) {},
      );
      expect(claimed, isFalse);
      expect(calls, isEmpty);
      expect(claimedWithoutRunner, isEmpty);
    });
  });

  group('DesktopCoordinator', () {
    late FakeWindowPort window;
    late FakeSessionMarkerPort marker;

    late FakeTrayPort tray;

    DesktopCoordinator coordinator(
      StartupPort startup, {
      bool startHidden = false,
    }) => DesktopCoordinator(
      config: DesktopConfig(
        appId: 'test.app',
        appName: 'Test',
        tray: const TrayConfig(iconAsset: 'assets/icon.ico'),
        startHidden: startHidden,
        sessionLedger: true,
      ),
      window: window,
      tray: tray,
      singleInstance: FakeSingleInstancePort(),
      sessionMarker: marker,
      startup: startup,
    );

    setUp(() {
      window = FakeWindowPort();
      tray = FakeTrayPort();
      marker = FakeSessionMarkerPort();
    });

    test('keeps a tray start hidden at the first frame', () async {
      final startup = FakeStartupPort();
      await coordinator(startup, startHidden: true).initialize();
      expect(startup.startHidden, [true]);
      expect(window.visible, isFalse);
    });

    test('shows the first frame when the tray is missing', () async {
      tray.supported = false;
      final startup = FakeStartupPort(hidden: true);
      await coordinator(startup, startHidden: true).initialize();
      expect(startup.startHidden, [false]);
      expect(marker.marker, contains('visible'));
    });

    test('shows the first frame of a normal start', () async {
      final startup = FakeStartupPort();
      await coordinator(startup).initialize();
      expect(startup.startHidden, [false]);
      expect(marker.marker, contains('visible'));
    });

    test('records an auto-start as hidden', () async {
      await coordinator(FakeStartupPort(autoStart: true)).initialize();
      expect(marker.marker, contains('hidden'));
    });
  });
}
