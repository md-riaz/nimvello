import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';

class _CountingObserver extends BootObserver {
  int count = 0;

  @override
  void onMeasurement(BootMeasurement measurement) => count++;
}

/// Prints the cost of one measured step. It asserts no time limit, because a
/// shared CI machine would make that fail at random. The numbers from a run are
/// recorded in docs/packages/core.md.
void main() {
  test('boot timer overhead per step', () async {
    const steps = 20000;

    Future<double> microsecondsPerStep(NimvelloContext context) async {
      Future<void> run() async {
        for (var i = 0; i < steps; i++) {
          await context.measure('step', () async {});
        }
      }

      await run(); // Warm up.
      final stopwatch = Stopwatch()..start();
      await run();
      return stopwatch.elapsedMicroseconds / steps;
    }

    final observer = _CountingObserver();
    final disabled = await microsecondsPerStep(const NimvelloContext(null));
    final enabled = await microsecondsPerStep(
      NimvelloContext(null, timer: BootTimer(observer: observer)),
    );

    // ignore: avoid_print
    print(
      'boot timer, per step: no timer ${disabled.toStringAsFixed(2)} us, '
      'timer and observer ${enabled.toStringAsFixed(2)} us',
    );
    expect(observer.count, steps * 2);
  });
}
