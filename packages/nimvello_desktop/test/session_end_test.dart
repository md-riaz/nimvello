import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeWindowPort window;
  late FakePowerPort power;
  late FakeSessionMarkerPort marker;
  late FakeSessionEndPort sessionEnd;

  setUp(() {
    window = FakeWindowPort();
    power = FakePowerPort();
    marker = FakeSessionMarkerPort();
    sessionEnd = FakeSessionEndPort(marker: marker);
  });

  Future<DesktopCoordinator> launch({bool closeToTray = true}) async {
    final coordinator = DesktopCoordinator(
      config: DesktopConfig(
        appId: 'com.test.app',
        appName: 'Test',
        tray: const TrayConfig(iconAsset: 'assets/icon.ico'),
        closeToTray: closeToTray,
        sessionLedger: true,
      ),
      window: window,
      tray: FakeTrayPort(),
      power: power,
      singleInstance: FakeSingleInstancePort(),
      sessionMarker: marker,
      sessionEnd: sessionEnd,
    );
    await coordinator.initialize();
    return coordinator;
  }

  /// What a launch reports after the process was ended at this point.
  Future<PreviousSession> afterKill() async {
    final next = SessionLedger(FakeSessionMarkerPort(marker.marker));
    await next.begin();
    return next.previous;
  }

  Object? intentIn(String? armed) =>
      (jsonDecode(armed!) as Map<String, Object?>)['intent'];

  test('a shutdown is graceful even if the process ends at once', () async {
    await launch();
    sessionEnd.end();

    final previous = await afterKill();
    expect(previous.outcome, PreviousSessionOutcome.graceful);
    expect(previous.exitIntent, ExitIntent.systemShutdown);
    expect(previous.lastState, SessionState.visible);
  });

  test('an installer closing the app is an update restart', () async {
    await launch();
    sessionEnd.end(closeApp: true);

    expect((await afterKill()).exitIntent, ExitIntent.updateRestart);
  });

  test('a session that does not end stays active', () async {
    await launch();

    expect(
      (await afterKill()).outcome,
      PreviousSessionOutcome.ungracefulUnknown,
    );
  });

  test('later changes do not clear the record', () async {
    final coordinator = await launch();
    final events = <DesktopEvent>[];
    coordinator.events.listen(events.add);
    sessionEnd.end();
    await pumpEventQueue();

    await coordinator.hide();
    await coordinator.show();
    power
      ..add(PowerSignal.suspending)
      ..add(PowerSignal.resumed);
    await coordinator.recordExitIntent(ExitIntent.appRestart);
    await coordinator.quit();
    await pumpEventQueue();

    expect((await afterKill()).exitIntent, ExitIntent.systemShutdown);
    final ending = events.singleWhere(
      (event) => event.type == DesktopEventType.sessionEnding,
    );
    expect(ending.data, {'intent': 'systemShutdown'});
  });

  test('every write arms the latest state', () async {
    final coordinator = await launch();
    await coordinator.hide();

    expect(sessionEnd.shutdownMarker, contains('"state":"hidden"'));
    expect(intentIn(sessionEnd.shutdownMarker), 'systemShutdown');
    expect(intentIn(sessionEnd.closeAppMarker), 'updateRestart');
  });

  for (final intent in [
    ExitIntent.userQuit,
    ExitIntent.updateRestart,
    ExitIntent.appRestart,
  ]) {
    test('keeps an earlier ${intent.name} intent', () async {
      final coordinator = await launch();
      await coordinator.recordExitIntent(intent);

      expect(intentIn(sessionEnd.shutdownMarker), intent.name);
      expect(intentIn(sessionEnd.closeAppMarker), intent.name);
      sessionEnd.end();
      await pumpEventQueue();
      expect((await afterKill()).exitIntent, intent);
    });
  }

  for (final (closeApp, survives) in [(true, true), (false, false)]) {
    test('${closeApp ? 'an installer' : 'a shutdown'} that leaves the app '
        'running ${survives ? 'is forgotten' : 'stays recorded'}', () async {
      final ledger = SessionLedger(
        marker,
        end: sessionEnd,
        closeAppGrace: const Duration(milliseconds: 20),
      );
      addTearDown(ledger.dispose);
      await ledger.begin();
      await ledger.started(SessionState.visible);
      final intent = closeApp
          ? ExitIntent.updateRestart
          : ExitIntent.systemShutdown;
      await ledger.endSession(intent);
      await ledger.setState(SessionState.hidden);
      expect((await afterKill()).exitIntent, intent);

      await Future<void>.delayed(const Duration(milliseconds: 60));

      final previous = await afterKill();
      if (survives) {
        // A crash from now on is not graceful, and the next shutdown is armed.
        expect(previous.outcome, PreviousSessionOutcome.ungracefulUnknown);
        expect(previous.lastState, SessionState.hidden);
        expect(intentIn(sessionEnd.shutdownMarker), 'systemShutdown');
      } else {
        expect(previous.exitIntent, ExitIntent.systemShutdown);
      }
    });
  }

  test('a forced close quits in order, even with close to tray', () async {
    final coordinator = await launch();
    final events = <DesktopEvent>[];
    coordinator.events.listen(events.add);

    window.onForcedClose!();
    await pumpEventQueue();

    expect(window.closed, isTrue);
    expect((await afterKill()).exitIntent, ExitIntent.userQuit);
    expect(events.single.type, DesktopEventType.closeRequested);
    expect(events.single.data, {'hidden': false});
  });

  test('a forced close keeps an earlier intent', () async {
    final coordinator = await launch();
    await coordinator.recordExitIntent(ExitIntent.updateRestart);

    window.onForcedClose!();
    await pumpEventQueue();

    expect((await afterKill()).exitIntent, ExitIntent.updateRestart);
  });

  test('dispose disarms', () async {
    final coordinator = await launch();
    await coordinator.dispose();

    expect(sessionEnd.shutdownMarker, isNull);
  });

  group('WindowsSessionEndAdapter', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel(DesktopStartup.channelName);
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('arms the native plugin and reports the session end', () async {
      final adapter = WindowsSessionEndAdapter(
        markerPath: () async => 'marker.json',
        isWindows: () => true,
      );
      final ending = <ExitIntent>[];
      adapter.ending.listen(ending.add);
      await adapter.arm(shutdownMarker: 'a', closeAppMarker: 'b');
      await adapter.disarm();
      await messenger.handlePlatformMessage(
        '${DesktopStartup.channelName}/session',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('sessionEnding', 'updateRestart'),
        ),
        (_) {},
      );
      await pumpEventQueue();

      expect(calls.map((call) => call.method), [
        'armSessionEnd',
        'disarmSessionEnd',
      ]);
      expect(calls.first.arguments, {
        'path': 'marker.json',
        'shutdownMarker': 'a',
        'closeAppMarker': 'b',
      });
      expect(ending, [ExitIntent.updateRestart]);
    });

    test('does nothing on other platforms', () async {
      final adapter = WindowsSessionEndAdapter(
        markerPath: () async => throw StateError('not needed'),
        isWindows: () => false,
      );
      await adapter.arm(shutdownMarker: 'a', closeAppMarker: 'b');
      await adapter.disarm();

      expect(calls, isEmpty);
    });
  });
}
