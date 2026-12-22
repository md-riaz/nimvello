import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

class _StepPlugin extends NimvelloPlugin {
  const _StepPlugin();

  @override
  String get name => 'step_plugin';

  @override
  Future<void> register(NimvelloContext context) =>
      context.measure('open_queue', () async {});
}

class _FailingPlugin extends NimvelloPlugin {
  const _FailingPlugin();

  @override
  String get name => 'failing_plugin';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('https://example.test/?token=secret');
}

class _ThrowingObserver extends BootObserver {
  const _ThrowingObserver();

  @override
  void onMeasurement(BootMeasurement measurement) => throw StateError('no');

  @override
  void onComplete(BootReport report) => throw StateError('no');
}

void main() {
  tearDown(() async => Nimvello.reset());

  List<(BootPhase, String?, String)> steps(BootReport report) => [
    for (final m in report.measurements) (m.phase, m.parent, m.component),
  ];

  test('boot without a timer has no report', () async {
    await Nimvello.testBoot();
    expect(Nimvello.bootReport, isNull);
  });

  test('a cold boot reports the same phases every time', () async {
    for (var i = 0; i < 2; i++) {
      await Nimvello.testBoot(
        timer: BootTimer(),
        plugins: const [_StepPlugin()],
      );
      final report = Nimvello.bootReport!;

      expect(report.outcome, BootOutcome.success);
      expect(steps(report), [
        (BootPhase.storage, null, 'storage'),
        (BootPhase.auth, null, 'auth'),
        (BootPhase.plugin, 'step_plugin', 'open_queue'),
        (BootPhase.plugin, null, 'step_plugin'),
      ]);
      expect(
        report.measurements.map((m) => m.start + m.duration),
        everyElement(lessThanOrEqualTo(report.duration)),
      );
    }

    await Nimvello.reset();
    expect(Nimvello.bootReport, isNull);
  });

  test('a failed boot still reports, without the exception message', () async {
    await expectLater(
      Nimvello.testBoot(timer: BootTimer(), plugins: const [_FailingPlugin()]),
      throwsStateError,
    );

    final report = Nimvello.bootReport!;
    expect(report.outcome, BootOutcome.failure);
    expect(report.errorCode, BootErrorCode.invalidState);
    expect(report.measurements.last.component, 'failing_plugin');
    expect(report.measurements.last.errorCode, BootErrorCode.invalidState);
    expect('$report ${report.measurements}', isNot(contains('secret')));
  });

  test('a failing observer does not fail the boot', () async {
    await Nimvello.testBoot(
      timer: BootTimer(observer: const _ThrowingObserver()),
    );

    expect(Nimvello.isBooted, isTrue);
    expect(Nimvello.bootReport!.outcome, BootOutcome.success);
  });
}
