import 'dart:async';

import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;

/// The part of startup a [BootMeasurement] belongs to.
enum BootPhase {
  /// Opening preferences and secure storage.
  storage,

  /// Restoring the persisted session.
  auth,

  /// Preparing notifications for a restored session.
  notifications,

  /// A plugin's `register`, or a step inside it when
  /// [BootMeasurement.parent] is set.
  plugin,

  /// A step or milestone the app measured itself.
  app,
}

/// How a measured step, or the whole boot, ended.
enum BootOutcome { success, failure, cancelled, timeout }

/// Why a step did not succeed. The set is fixed so a report can never carry an
/// exception message.
enum BootErrorCode {
  /// A `TimeoutException`.
  timeout,

  /// A [BootCancelledException].
  cancelled,

  /// A `StateError`.
  invalidState,

  /// An `ArgumentError`.
  invalidArgument,

  /// An `UnsupportedError`.
  unsupported,

  /// A `MissingPluginException`.
  missingPlugin,

  /// A `PlatformException`.
  platform,

  /// Anything else.
  unknown,
}

/// Throw this from a measured step to report it as [BootOutcome.cancelled].
class BootCancelledException implements Exception {
  const BootCancelledException();

  @override
  String toString() => 'BootCancelledException';
}

/// One measured step of startup.
///
/// It holds no configuration, no exception message, and no user data.
final class BootMeasurement {
  const BootMeasurement({
    required this.phase,
    required this.component,
    required this.start,
    required this.duration,
    this.parent,
    this.outcome = BootOutcome.success,
    this.errorCode,
  });

  final BootPhase phase;

  /// A short identifier such as `storage` or `nimvello_db`.
  final String component;

  /// The component this step ran inside, or `null` at the top level.
  final String? parent;

  /// When the step began, counted from the creation of the [BootTimer].
  final Duration start;

  /// How long the step took. Zero for a [BootTimer.mark].
  final Duration duration;

  final BootOutcome outcome;

  /// Set whenever [outcome] is not [BootOutcome.success].
  final BootErrorCode? errorCode;

  @override
  String toString() =>
      'BootMeasurement(${phase.name}, '
      '${parent == null ? '' : '$parent/'}$component, '
      'start: $start, duration: $duration, outcome: ${outcome.name}'
      '${errorCode == null ? '' : ', errorCode: ${errorCode!.name}'})';
}

/// Everything measured up to the end of `Nimvello.boot()`.
final class BootReport {
  const BootReport({
    required this.measurements,
    required this.duration,
    this.outcome = BootOutcome.success,
    this.errorCode,
  });

  /// Steps in the order they finished, so a nested step comes before the one
  /// that contains it. Unmodifiable.
  final List<BootMeasurement> measurements;

  /// Time from the creation of the [BootTimer] to the end of the boot.
  final Duration duration;

  final BootOutcome outcome;

  /// Set whenever [outcome] is not [BootOutcome.success].
  final BootErrorCode? errorCode;

  @override
  String toString() =>
      'BootReport(duration: $duration, outcome: ${outcome.name}, '
      'measurements: ${measurements.length})';
}

/// Receives boot measurements as they happen. Extend it and override what you
/// need.
///
/// An observer that throws, or returns a future that fails, is ignored, and
/// startup never waits for that future. The call itself is synchronous, so do
/// slow work after an `await` or later.
abstract class BootObserver {
  const BootObserver();

  /// Called when a step finishes, including app steps after the boot.
  FutureOr<void> onMeasurement(BootMeasurement measurement) {}

  /// Called once `Nimvello.boot()` has succeeded or failed.
  FutureOr<void> onComplete(BootReport report) {}
}

/// Measures startup with a monotonic clock.
///
/// Create one at the top of `main()` and pass it to `Nimvello.boot(timer:)`.
/// Without a timer, nothing is measured. Use one timer per boot.
///
/// ```dart
/// final timer = BootTimer(observer: MyBootObserver());
/// await Nimvello.boot(config: config, timer: timer);
/// runApp(const MyApp());
/// WidgetsBinding.instance.addPostFrameCallback(
///   (_) => timer.mark('first_frame'),
/// );
/// ```
class BootTimer {
  /// [clock] returns the time elapsed since the timer was created. Override it
  /// in tests.
  BootTimer({this.observer, Duration Function()? clock})
    : _clock = clock ?? _stopwatchClock();

  final BootObserver? observer;
  final Duration Function() _clock;
  final List<BootMeasurement> _measurements = [];

  static final RegExp _safeName = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');

  static Duration Function() _stopwatchClock() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  /// Everything measured so far, in the order it finished.
  List<BootMeasurement> get measurements => List.unmodifiable(_measurements);

  /// Runs [body] and records how long it took and how it ended. An error is
  /// recorded as a [BootErrorCode] and rethrown.
  ///
  /// [component] names the step. Use a constant of up to 64 letters, digits,
  /// `_`, `-`, or `.`; any other name is reported as `unnamed`.
  Future<T> measure<T>(
    String component,
    Future<T> Function() body, {
    BootPhase phase = BootPhase.app,
    String? parent,
  }) async {
    final start = _clock();
    try {
      final result = await body();
      _record(phase, component, parent: parent, start: start);
      return result;
    } on Object catch (error) {
      _record(phase, component, parent: parent, start: start, error: error);
      rethrow;
    }
  }

  /// Records that the app reached [component], such as `first_frame`.
  void mark(String component) {
    final now = _clock();
    _record(BootPhase.app, component, start: now, end: now);
  }

  /// Ends the boot and returns its report. `Nimvello.boot()` calls this.
  BootReport complete({Object? error}) {
    final errorCode = _errorCodeOf(error);
    final report = BootReport(
      measurements: measurements,
      duration: _clock(),
      outcome: _outcomeOf(errorCode),
      errorCode: errorCode,
    );
    _notify((observer) => observer.onComplete(report));
    return report;
  }

  void _record(
    BootPhase phase,
    String component, {
    required Duration start,
    Duration? end,
    String? parent,
    Object? error,
  }) {
    final errorCode = _errorCodeOf(error);
    final measurement = BootMeasurement(
      phase: phase,
      component: _safe(component),
      parent: parent == null ? null : _safe(parent),
      start: start,
      duration: (end ?? _clock()) - start,
      outcome: _outcomeOf(errorCode),
      errorCode: errorCode,
    );
    _measurements.add(measurement);
    _notify((observer) => observer.onMeasurement(measurement));
  }

  void _notify(FutureOr<void> Function(BootObserver observer) send) {
    final observer = this.observer;
    if (observer == null) return;
    // Future.sync turns a synchronous throw into a failed future, so both
    // kinds of observer failure are dropped here.
    Future<void>.sync(() => send(observer)).ignore();
  }

  static String _safe(String name) =>
      _safeName.hasMatch(name) ? name : 'unnamed';

  static BootErrorCode? _errorCodeOf(Object? error) => switch (error) {
    null => null,
    TimeoutException() => BootErrorCode.timeout,
    BootCancelledException() => BootErrorCode.cancelled,
    StateError() => BootErrorCode.invalidState,
    ArgumentError() => BootErrorCode.invalidArgument,
    UnsupportedError() => BootErrorCode.unsupported,
    MissingPluginException() => BootErrorCode.missingPlugin,
    PlatformException() => BootErrorCode.platform,
    _ => BootErrorCode.unknown,
  };

  static BootOutcome _outcomeOf(BootErrorCode? code) => switch (code) {
    null => BootOutcome.success,
    BootErrorCode.timeout => BootOutcome.timeout,
    BootErrorCode.cancelled => BootOutcome.cancelled,
    _ => BootOutcome.failure,
  };
}
