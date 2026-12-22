import 'dart:convert';

import '../ports.dart';

/// Why the app is about to exit, as far as the app itself knows.
enum ExitIntent {
  /// The user chose Quit, or closed a window that does not hide to the tray.
  userQuit,

  /// The app is restarting to finish an update.
  updateRestart,

  /// The app is restarting itself for another reason.
  appRestart,

  /// The system told the app that it is shutting down or signing out.
  systemShutdown,
}

/// How the session before this one ended.
enum PreviousSessionOutcome {
  /// There is no record of an earlier session.
  none,

  /// The app recorded an [ExitIntent] before it exited.
  graceful,

  /// The app did not record an exit. The cause is not known: it can be a
  /// crash, a forced end, a power loss, or an exit the app never reported.
  ungracefulUnknown,
}

/// The last state a session reached.
enum SessionState { starting, visible, hidden, suspended }

/// What is known about the session before this one.
final class PreviousSession {
  const PreviousSession({
    required this.outcome,
    this.exitIntent,
    this.lastState,
  });

  const PreviousSession.none() : this(outcome: PreviousSessionOutcome.none);

  final PreviousSessionOutcome outcome;

  /// Set only when [outcome] is [PreviousSessionOutcome.graceful].
  final ExitIntent? exitIntent;

  /// The last recorded state, or `null` when it was not readable.
  final SessionState? lastState;

  @override
  bool operator ==(Object other) =>
      other is PreviousSession &&
      other.outcome == outcome &&
      other.exitIntent == exitIntent &&
      other.lastState == lastState;

  @override
  int get hashCode => Object.hash(outcome, exitIntent, lastState);

  @override
  String toString() =>
      'PreviousSession(${outcome.name}'
      '${exitIntent == null ? '' : ', exitIntent: ${exitIntent!.name}'}'
      '${lastState == null ? '' : ', lastState: ${lastState!.name}'})';
}

/// Keeps one small marker that says whether this session has exited on
/// purpose. `DesktopCoordinator` drives it when `DesktopConfig.sessionLedger`
/// is on.
///
/// The marker holds a format version, one boolean, and two enum names. It
/// never holds arguments, links, titles, or identifiers.
class SessionLedger {
  SessionLedger(this._port);

  static const _version = 1;

  final SessionMarkerPort _port;
  PreviousSession _previous = const PreviousSession.none();
  SessionState _state = SessionState.starting;
  SessionState _stateBeforeSuspend = SessionState.starting;
  ExitIntent? _intent;
  int _revision = 0;
  bool _saved = false;
  Future<void> _writes = Future<void>.value();

  /// How the session before this one ended. Known once [begin] has read the
  /// marker.
  PreviousSession get previous => _previous;

  /// Reads the previous session's marker, then marks this session active.
  Future<void> begin() async {
    _previous = _parse(await _port.read());
    await _write();
  }

  /// Records the [state] in which startup ended, unless the session has already
  /// moved on, for example because the user opened it from the tray.
  Future<void> started(SessionState state) async {
    if (_state == SessionState.suspended) {
      if (_stateBeforeSuspend == SessionState.starting) {
        _stateBeforeSuspend = state;
      }
      return;
    }
    if (_state == SessionState.starting && _intent == null) {
      await setState(state);
    }
  }

  /// Records a state change. A session that carries on after an exit intent
  /// was recorded is active again.
  Future<void> setState(SessionState state) async {
    if (_state == state && _intent == null && _saved) return;
    _state = state;
    _intent = null;
    await _write();
  }

  Future<void> suspend() {
    if (_state != SessionState.suspended) _stateBeforeSuspend = _state;
    return setState(SessionState.suspended);
  }

  Future<void> resume() async {
    if (_state == SessionState.suspended) await setState(_stateBeforeSuspend);
  }

  /// The intent recorded for the exit in progress, if any.
  ExitIntent? get exitIntent => _intent;

  /// Marks the session as ended on purpose.
  Future<void> recordExit(ExitIntent intent) {
    _intent = intent;
    return _write();
  }

  /// Marks the session active again after an exit that did not happen.
  Future<void> cancelExit() {
    _intent = null;
    return _write();
  }

  Future<void> _write() {
    final marker = jsonEncode({
      'version': _version,
      'active': _intent == null,
      'state': _state.name,
      'intent': _intent?.name,
    });
    final revision = ++_revision;
    _saved = false;
    final next = _writes.then((_) async {
      await _port.write(marker);
      // An older marker says nothing about the ones queued after it.
      if (revision == _revision) _saved = true;
    });
    // A failed write must not block the ones after it.
    _writes = next.catchError((Object _) {});
    return next;
  }

  static PreviousSession _parse(String? marker) {
    if (marker == null) return const PreviousSession.none();
    // Anything unreadable proves only that a session existed.
    Object? json;
    try {
      json = jsonDecode(marker);
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?> || json['version'] != _version) {
      return const PreviousSession(
        outcome: PreviousSessionOutcome.ungracefulUnknown,
      );
    }
    final state = SessionState.values.asNameMap()[json['state']];
    final intent = ExitIntent.values.asNameMap()[json['intent']];
    if (json['active'] == false && intent != null) {
      return PreviousSession(
        outcome: PreviousSessionOutcome.graceful,
        exitIntent: intent,
        lastState: state,
      );
    }
    return PreviousSession(
      outcome: PreviousSessionOutcome.ungracefulUnknown,
      lastState: state,
    );
  }
}
