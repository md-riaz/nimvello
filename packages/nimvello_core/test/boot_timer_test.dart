import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';

class _RecordingObserver extends BootObserver {
  final measured = <BootMeasurement>[];
  final reports = <BootReport>[];

  @override
  void onMeasurement(BootMeasurement measurement) => measured.add(measurement);

  @override
  void onComplete(BootReport report) => reports.add(report);
}

class _ThrowingObserver extends BootObserver {
  @override
  void onMeasurement(BootMeasurement measurement) => throw StateError('sync');

  @override
  Future<void> onComplete(BootReport report) async => throw StateError('async');
}

void main() {
  late Duration now;

  setUp(() => now = Duration.zero);

  BootTimer buildTimer([BootObserver? observer]) =>
      BootTimer(observer: observer, clock: () => now);

  void advance(int milliseconds) => now += Duration(milliseconds: milliseconds);

  test('records order, start and duration from the injected clock', () async {
    final observer = _RecordingObserver();
    final timer = buildTimer(observer);

    advance(5);
    await timer.measure('storage', phase: BootPhase.storage, () async {
      advance(20);
    });
    advance(1);
    final value = await timer.measure('config', () async {
      advance(7);
      return 42;
    });
    final report = timer.complete();
    advance(100);
    timer.mark('first_frame');

    expect(value, 42);
    expect(report.duration, const Duration(milliseconds: 33));
    expect(report.outcome, BootOutcome.success);
    expect(report.errorCode, isNull);
    expect(report.measurements.map((m) => m.component), ['storage', 'config']);
    expect(report.measurements.map((m) => m.phase), [
      BootPhase.storage,
      BootPhase.app,
    ]);
    expect(report.measurements.map((m) => m.start.inMilliseconds), [5, 26]);
    expect(report.measurements.map((m) => m.duration.inMilliseconds), [20, 7]);
    expect(() => report.measurements.clear(), throwsUnsupportedError);

    // A milestone after the boot reaches the observer but not the report.
    expect(observer.reports, [same(report)]);
    expect(observer.measured.last.component, 'first_frame');
    expect(observer.measured.last.start, const Duration(milliseconds: 133));
    expect(observer.measured.last.duration, Duration.zero);
    expect(timer.measurements, hasLength(3));
  });

  test('the default clock never runs backwards', () async {
    final timer = BootTimer();
    await timer.measure('first', () async {});
    await timer.measure('second', () async {});

    final [first, second] = timer.measurements;
    expect(first.duration, greaterThanOrEqualTo(Duration.zero));
    expect(second.start, greaterThanOrEqualTo(first.start + first.duration));
  });

  final outcomes = <Object, (BootOutcome, BootErrorCode)>{
    TimeoutException('secret'): (BootOutcome.timeout, BootErrorCode.timeout),
    const BootCancelledException(): (
      BootOutcome.cancelled,
      BootErrorCode.cancelled,
    ),
    StateError('secret'): (BootOutcome.failure, BootErrorCode.invalidState),
    ArgumentError('secret'): (
      BootOutcome.failure,
      BootErrorCode.invalidArgument,
    ),
    UnsupportedError('secret'): (
      BootOutcome.failure,
      BootErrorCode.unsupported,
    ),
    MissingPluginException('secret'): (
      BootOutcome.failure,
      BootErrorCode.missingPlugin,
    ),
    PlatformException(code: 'secret'): (
      BootOutcome.failure,
      BootErrorCode.platform,
    ),
    Exception('secret'): (BootOutcome.failure, BootErrorCode.unknown),
  };
  for (final MapEntry(key: error, value: expected) in outcomes.entries) {
    test('reports ${error.runtimeType} without its message', () async {
      final timer = buildTimer();

      await expectLater(
        timer.measure('step', () async => throw error),
        throwsA(same(error)),
      );
      final report = timer.complete(error: error);

      final measurement = timer.measurements.single;
      expect((measurement.outcome, measurement.errorCode), expected);
      expect((report.outcome, report.errorCode), expected);
      expect('$measurement $report', isNot(contains('secret')));
    });
  }

  test('a failing observer changes nothing', () async {
    final timer = buildTimer(_ThrowingObserver());

    expect(await timer.measure('step', () async => 1), 1);
    expect(timer.complete().outcome, BootOutcome.success);
    // Lets a leaked asynchronous error surface and fail this test.
    await Future<void>.delayed(Duration.zero);
  });

  test('replaces a name that could carry data', () async {
    final timer = buildTimer();

    await timer.measure('https://example.com?token=1', () async {});
    timer.mark('');
    timer.mark('a' * 65);

    expect(timer.measurements.map((m) => m.component), [
      'unnamed',
      'unnamed',
      'unnamed',
    ]);
  });

  test('a plugin context nests its steps under the plugin', () async {
    final timer = buildTimer();
    final context = NimvelloContext(null, timer: timer, component: 'my_plugin');

    expect(await context.measure('open', () async => 'opened'), 'opened');

    final measurement = timer.measurements.single;
    expect(measurement.phase, BootPhase.plugin);
    expect(measurement.component, 'open');
    expect(measurement.parent, 'my_plugin');
  });

  test('a plugin context without a timer only runs the step', () async {
    const context = NimvelloContext(null);

    expect(await context.measure('open', () async => 'opened'), 'opened');
  });
}
