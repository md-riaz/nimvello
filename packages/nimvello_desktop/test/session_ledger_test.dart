import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_desktop/nimvello_desktop.dart';
import 'package:nimvello_desktop/testing.dart';

/// A second copy: the platform hands its arguments over and ends the process,
/// so the claim never returns.
class _SecondCopyPort implements SingleInstancePort {
  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) => Completer<bool>().future;
}

class _FailingClosePort extends FakeWindowPort {
  @override
  Future<void> close() async => throw StateError('close failed');
}

class _ThirdWriteFailsPort extends FakeSessionMarkerPort {
  int _count = 0;

  @override
  Future<void> write(String marker) {
    failWrites = ++_count == 3;
    return super.write(marker);
  }
}

void main() {
  late FakeWindowPort window;
  late FakeTrayPort tray;
  late FakePowerPort power;
  late FakeSessionMarkerPort marker;

  DesktopCoordinator buildCoordinator({
    SingleInstancePort? singleInstance,
    bool sessionLedger = true,
    bool closeToTray = true,
    bool startHidden = false,
  }) => DesktopCoordinator(
    config: DesktopConfig(
      appId: 'com.test.app',
      appName: 'Test',
      launchArguments: const ['myapp://account/secret'],
      tray: const TrayConfig(iconAsset: 'assets/icon.ico'),
      closeToTray: closeToTray,
      startHidden: startHidden,
      sessionLedger: sessionLedger,
    ),
    window: window,
    tray: tray,
    power: power,
    singleInstance: singleInstance ?? FakeSingleInstancePort(),
    sessionMarker: marker,
  );

  Future<PreviousSession> nextLaunch() async {
    final next = buildCoordinator();
    await next.initialize();
    return next.previousSession;
  }

  setUp(() {
    window = FakeWindowPort();
    tray = FakeTrayPort();
    power = FakePowerPort();
    marker = FakeSessionMarkerPort();
  });

  group('previous session', () {
    test('is none on the first launch', () async {
      final coordinator = buildCoordinator();
      expect(coordinator.previousSession, const PreviousSession.none());
      await coordinator.initialize();
      expect(coordinator.previousSession, const PreviousSession.none());
    });

    test('is graceful after Quit, with the default intent', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.quit();

      expect(window.closed, isTrue);
      expect(
        await nextLaunch(),
        const PreviousSession(
          outcome: PreviousSessionOutcome.graceful,
          exitIntent: ExitIntent.userQuit,
          lastState: SessionState.visible,
        ),
      );
    });

    test('is graceful after closing a window that does not hide', () async {
      final coordinator = buildCoordinator(closeToTray: false);
      await coordinator.initialize();
      window.onCloseRequested!();
      await pumpEventQueue();

      expect((await nextLaunch()).exitIntent, ExitIntent.userQuit);
    });

    for (final intent in ExitIntent.values) {
      test('keeps the ${intent.name} intent', () async {
        final coordinator = buildCoordinator();
        await coordinator.initialize();
        await coordinator.quit(intent: intent);

        expect((await nextLaunch()).exitIntent, intent);
      });
    }

    test('keeps an intent recorded before an external exit', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.recordExitIntent(ExitIntent.updateRestart);

      expect((await nextLaunch()).exitIntent, ExitIntent.updateRestart);
    });

    test('an installer can close an app that hides to the tray', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.recordExitIntent(ExitIntent.updateRestart);
      window.onCloseRequested!();
      await pumpEventQueue();

      expect(window.closed, isTrue);
      expect((await nextLaunch()).exitIntent, ExitIntent.updateRestart);
    });

    test('quit does not replace an intent recorded earlier', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.recordExitIntent(ExitIntent.updateRestart);
      await coordinator.quit();

      expect((await nextLaunch()).exitIntent, ExitIntent.updateRestart);
    });

    test('is unknown after an abrupt end', () async {
      await buildCoordinator().initialize();

      expect(
        await nextLaunch(),
        const PreviousSession(
          outcome: PreviousSessionOutcome.ungracefulUnknown,
          lastState: SessionState.visible,
        ),
      );
    });

    test('is unknown when the app carried on after an intent', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.recordExitIntent(ExitIntent.updateRestart);
      await coordinator.show();

      expect(
        (await nextLaunch()).outcome,
        PreviousSessionOutcome.ungracefulUnknown,
      );
    });

    test('is unknown when the window failed to close', () async {
      window = _FailingClosePort();
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await expectLater(coordinator.quit(), throwsStateError);
      await coordinator.hide();

      window = FakeWindowPort();
      expect(
        await nextLaunch(),
        const PreviousSession(
          outcome: PreviousSessionOutcome.ungracefulUnknown,
          lastState: SessionState.hidden,
        ),
      );
    });

    test('the window stays until the exit is recorded', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      final write = Completer<void>();
      marker.gate = write.future;
      final quit = coordinator.quit();
      await pumpEventQueue();

      expect(window.onCloseRequested!(), isFalse);
      expect(window.closed, isFalse);
      write.complete();
      await quit;
      expect(window.closed, isTrue);
      expect((await nextLaunch()).outcome, PreviousSessionOutcome.graceful);
    });
  });

  group('last state', () {
    test('hiding to the tray is not an exit', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      window.onCloseRequested!();
      await pumpEventQueue();

      expect(window.visible, isFalse);
      expect(
        await nextLaunch(),
        const PreviousSession(
          outcome: PreviousSessionOutcome.ungracefulUnknown,
          lastState: SessionState.hidden,
        ),
      );
    });

    test('is hidden when the app started in the tray', () async {
      await buildCoordinator(startHidden: true).initialize();

      expect((await nextLaunch()).lastState, SessionState.hidden);
    });

    test('keeps a change made while startup was still running', () async {
      final ledger = SessionLedger(marker);
      await ledger.begin();
      await ledger.setState(SessionState.visible);
      await ledger.started(SessionState.hidden);
      expect(marker.marker, contains('visible'));

      final asleep = SessionLedger(marker);
      await asleep.begin();
      await asleep.suspend();
      await asleep.started(SessionState.hidden);
      expect(marker.marker, contains('suspended'));
      await asleep.resume();
      expect(marker.marker, contains('hidden'));
    });

    test('follows sleep and goes back on wake', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.hide();
      power.add(PowerSignal.suspending);
      await pumpEventQueue();
      expect(marker.marker, contains('suspended'));

      power.add(PowerSignal.resumed);
      await pumpEventQueue();
      expect(marker.marker, contains('hidden'));
    });

    test('a wake while quitting keeps the recorded exit', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      power.add(PowerSignal.suspending);
      await pumpEventQueue();
      await coordinator.quit();
      power.add(PowerSignal.resumed);
      await pumpEventQueue();

      expect((await nextLaunch()).outcome, PreviousSessionOutcome.graceful);
    });
  });

  group('safety', () {
    for (final broken in [
      '',
      '{"version":1,"active":fal',
      '[]',
      '"text"',
      '{}',
      '{"version":99,"active":false,"intent":"userQuit"}',
      '{"version":1,"active":false,"intent":"crashed","state":"unknown"}',
      '{"version":1,"active":"no","intent":7,"state":[]}',
    ]) {
      test('an unreadable record does not block startup: $broken', () async {
        marker.marker = broken;
        final coordinator = buildCoordinator();
        await coordinator.initialize();

        expect(
          coordinator.previousSession,
          const PreviousSession(
            outcome: PreviousSessionOutcome.ungracefulUnknown,
          ),
        );
        expect(coordinator.capabilities.problems, isEmpty);
        expect(coordinator.capabilities.window, isTrue);
      });
    }

    test('storage failures are reported and never block', () async {
      marker.failReads = true;
      final unreadable = buildCoordinator();
      await unreadable.initialize();
      expect(unreadable.previousSession, const PreviousSession.none());
      expect(
        unreadable.capabilities.problems,
        containsPair('sessionLedger', contains('not readable')),
      );

      marker.failReads = false;
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      marker.failWrites = true;
      await coordinator.hide();
      await coordinator.quit();
      expect(window.closed, isTrue);
    });

    test('a failed first write does not leave the old exit standing', () async {
      final first = buildCoordinator();
      await first.initialize();
      await first.quit();

      window = FakeWindowPort();
      marker.failWrites = true;
      final second = buildCoordinator();
      await second.initialize();
      expect(second.previousSession.outcome, PreviousSessionOutcome.graceful);
      expect(second.capabilities.problems, contains('sessionLedger'));
      marker.failWrites = false;
      await second.show();

      expect(
        (await nextLaunch()).outcome,
        PreviousSessionOutcome.ungracefulUnknown,
      );
    });

    test('retries when a later write failed after an earlier one', () async {
      final marker = _ThirdWriteFailsPort();
      final ledger = SessionLedger(marker);
      await ledger.begin();
      final exit = ledger.recordExit(ExitIntent.updateRestart);
      final failure = expectLater(
        ledger.setState(SessionState.visible),
        throwsStateError,
      );
      await exit;
      await failure;
      expect(marker.marker, contains('updateRestart'));

      await ledger.setState(SessionState.visible);
      expect(marker.marker, isNot(contains('updateRestart')));
    });

    test('a second copy never touches the record', () async {
      final first = buildCoordinator();
      await first.initialize();
      final before = marker.writes.length;

      final second = buildCoordinator(singleInstance: _SecondCopyPort());
      unawaited(second.initialize());
      await pumpEventQueue();

      expect(marker.writes, hasLength(before));
    });

    test('stays off without single-instance ownership', () async {
      final coordinator = buildCoordinator(
        singleInstance: FakeSingleInstancePort()..supported = false,
      );
      await coordinator.initialize();
      await coordinator.quit();

      expect(marker.writes, isEmpty);
      expect(coordinator.capabilities.problems, contains('sessionLedger'));
    });

    test('is opt-in', () async {
      final coordinator = buildCoordinator(sessionLedger: false);
      await coordinator.initialize();
      await coordinator.recordExitIntent(ExitIntent.appRestart);
      await coordinator.quit();

      expect(marker.writes, isEmpty);
      expect(coordinator.capabilities.problems, isEmpty);
    });

    test('writes only fixed fields', () async {
      final coordinator = buildCoordinator();
      await coordinator.initialize();
      await coordinator.hide();
      await coordinator.quit();

      for (final written in marker.writes) {
        final json = jsonDecode(written) as Map<String, Object?>;
        expect(json.keys, ['version', 'active', 'state', 'intent']);
        expect(written, isNot(contains('secret')));
      }
    });
  });

  group('FileSessionMarkerAdapter', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('nimvello_session');
    });

    tearDown(() => directory.delete(recursive: true));

    test('round-trips, replaces, and leaves no temporary file', () async {
      final file = File('${directory.path}/nested/session.json');
      final adapter = FileSessionMarkerAdapter(() async => file);

      expect(await adapter.read(), isNull);
      await adapter.write('first');
      await adapter.write('second');

      expect(await adapter.read(), 'second');
      expect(file.parent.listSync(), hasLength(1));
    });

    test('ignores a partial write from a process that died', () async {
      final file = File('${directory.path}/session.json');
      await file.writeAsString('complete');
      await File('${file.path}.tmp').writeAsString('part');

      final adapter = FileSessionMarkerAdapter(() async => file);
      expect(await adapter.read(), 'complete');
      await adapter.write('next');
      expect(await adapter.read(), 'next');
    });

    test('reads bytes that are not valid text', () async {
      final file = File('${directory.path}/session.json');
      await file.writeAsBytes([0xff, 0xfe, 0x00]);

      final adapter = FileSessionMarkerAdapter(() async => file);
      expect(await adapter.read(), isNotNull);
    });
  });
}
