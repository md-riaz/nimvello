import 'dart:async';

import '../event.dart';
import '../ports.dart';
import '../session/session_ledger.dart';
import 'async.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the state of this session: the ledger, sleep, the system ending it, and
/// whether an exit is in progress.
final class SessionController implements SessionConditions {
  SessionController({
    required this._marker,
    required this._end,
    required this._power,
    required this._events,
  });

  final SessionMarkerPort? _marker;
  final SessionEndPort? _end;
  final PowerPort? _power;
  final DesktopEventSink _events;

  SessionLedger? _ledger;
  PreviousSession _previous = const PreviousSession.none();
  StreamSubscription<ExitIntent>? _ending;
  StreamSubscription<PowerSignal>? _signals;
  bool _exiting = false;
  bool _asleep = false;

  @override
  bool get isExiting => _exiting;

  @override
  bool get isAsleep => _asleep;

  PreviousSession get previousSession => _previous;

  /// The exit intent recorded for this session, if any.
  ExitIntent? get exitIntent => _ledger?.exitIntent;

  void listenForSessionEnd() {
    _ending = _end?.ending.listen(_onSessionEnding);
  }

  /// Starts the ledger. [ownsInstance] says whether this process may write it.
  Future<void> openLedger(
    StartupReport report, {
    required bool ownsInstance,
  }) async {
    final marker = _marker;
    if (marker == null) return;
    if (!ownsInstance) {
      report.problems['sessionLedger'] = 'Needs single-instance ownership.';
      return;
    }
    await report.attempt('sessionLedger', () async {
      final ledger = SessionLedger(marker, end: _end);
      try {
        await ledger.begin();
      } finally {
        // Kept after a failure too: a later write can still replace the
        // record of the previous session, which would be wrong by then.
        _ledger = ledger;
        _previous = ledger.previous;
      }
      return true;
    });
  }

  /// Starts sleep and wake notices. [onTransition] is called once per sleep and
  /// once per wake, after [isAsleep] has changed.
  Future<bool> startPower(
    StartupReport report, {
    required void Function(PowerSignal signal) onTransition,
  }) async {
    final port = _power;
    return port != null &&
        await report.attempt('powerEvents', () async {
          if (!await port.start()) return false;
          _signals = port.signals.listen(
            (signal) {
              if (_applyPowerSignal(signal)) onTransition(signal);
            },
            onError: (_) {
              /* degraded; already started */
            },
          );
          return true;
        });
  }

  Future<void> started(SessionState state) =>
      _update((ledger) => ledger.started(state));

  Future<void> setState(SessionState state) =>
      _update((ledger) => ledger.setState(state));

  Future<void> recordExitIntent(ExitIntent intent) async {
    await _ledger?.recordExit(intent);
  }

  /// Records the exit: [requested], or the intent recorded earlier, or else a
  /// user quit. State changes are ignored from here until [cancelExit].
  Future<void> beginExit(ExitIntent? requested) async {
    _exiting = true;
    final ledger = _ledger;
    if (ledger == null) return;
    final reason = requested ?? ledger.exitIntent ?? ExitIntent.userQuit;
    // Quitting must not depend on the record.
    await ignoreErrors(() => ledger.recordExit(reason));
  }

  /// The exit did not happen.
  Future<void> cancelExit() async {
    _exiting = false;
    final ledger = _ledger;
    if (ledger != null) await ignoreErrors(ledger.cancelExit);
  }

  Future<void> cancelSubscriptions() async {
    await _ending?.cancel();
    await _signals?.cancel();
  }

  Future<void> dispose() async {
    await ignoreErrors(() async => _power?.stop());
    _ledger?.dispose();
    await ignoreErrors(() async => _end?.disarm());
  }

  /// Applies a state change to the ledger, unless the exit is already recorded.
  Future<void> _update(
    Future<void> Function(SessionLedger ledger) update,
  ) async {
    final ledger = _ledger;
    if (ledger == null || _exiting) return;
    await ignoreErrors(() => update(ledger));
  }

  /// Whether [signal] changed anything.
  bool _applyPowerSignal(PowerSignal signal) {
    switch (signal) {
      case PowerSignal.suspending:
        if (_asleep) return false;
        _asleep = true;
        _events.emit(const DesktopEvent(type: DesktopEventType.suspending));
        unawaited(_update((ledger) => ledger.suspend()));
      case PowerSignal.resumed:
        // The system can announce one wake more than once.
        if (!_asleep) return false;
        _asleep = false;
        _events.emit(const DesktopEvent(type: DesktopEventType.resumed));
        unawaited(_update((ledger) => ledger.resume()));
    }
    return true;
  }

  /// The native side has already written the marker. This keeps later state
  /// changes from replacing it.
  void _onSessionEnding(ExitIntent intent) {
    final ledger = _ledger;
    if (ledger != null) {
      unawaited(ignoreErrors(() => ledger.endSession(intent)));
    }
    _events.emit(
      DesktopEvent(
        type: DesktopEventType.sessionEnding,
        data: {'intent': intent.name},
      ),
    );
  }
}
