import 'dart:async';

import 'package:nimvello_realtime/nimvello_realtime.dart';

import '../diagnostics/diagnostics_log.dart';

/// An isolated, in-memory demonstration of the package's recovery client.
class RealtimeReadinessScenario
    implements RealtimeCheckpointStore, RealtimeReconciler {
  RealtimeReadinessScenario({
    required RealtimeConnection connection,
    required this.diagnostics,
    required Future<void> Function(String, Map<String, Object?>) subscribe,
    required Future<void> Function(String) unsubscribe,
  }) {
    client = RealtimeClient(
      connection: connection,
      scope: 'desktop-readiness',
      checkpoints: this,
      reconciler: this,
      decode: (frame) => frame as RealtimeMessage,
      accept: (message) async {
        acceptedIds.add(message.id);
        diagnostics.record('realtime-client', 'Accepted simulated event');
      },
      onSubscribe: subscribe,
      onUnsubscribe: unsubscribe,
    );
  }

  final ReadinessDiagnosticsLog diagnostics;
  late final RealtimeClient client;
  final List<RealtimeMessage> history = [];
  final Set<String> acceptedIds = {};
  String? cursor;

  Future<void> start({required bool online}) async {
    await client.subscribe('work-items');
    if (!online) client.offline();
    client.connect();
  }

  @override
  Future<String?> read(String scope) async => cursor;

  @override
  Future<void> write(String scope, String cursor) async {
    this.cursor = cursor;
  }

  @override
  Future<List<RealtimeMessage>> fetchAfter({
    required String scope,
    required String? cursor,
  }) async {
    final index = cursor == null
        ? -1
        : history.indexWhere((e) => e.cursor == cursor);
    if (cursor != null && index == -1) throw StateError('Unknown cursor');
    return history.sublist(index + 1);
  }
}

/// Deterministic transport for the sample; no socket or network is opened.
class SimulatedPackageConnection implements RealtimeConnection {
  final _states = StreamController<RealtimeState>.broadcast(sync: true);
  final _messages = StreamController<Object>.broadcast(sync: true);
  final _errors = StreamController<RealtimeFailure>.broadcast(sync: true);
  RealtimeState _state = RealtimeState.disconnected;
  bool _started = false;
  bool _online = true;
  bool _closed = false;

  @override
  RealtimeState get state => _state;
  @override
  Stream<RealtimeState> get states => _states.stream;
  @override
  Stream<Object> get messages => _messages.stream;
  @override
  Stream<RealtimeFailure> get errors => _errors.stream;

  void _setState(RealtimeState state) {
    if (_closed || _state == state) return;
    _state = state;
    _states.add(state);
  }

  @override
  void connect() {
    if (_closed || _started) return;
    _started = true;
    _setState(_online ? RealtimeState.connected : RealtimeState.paused);
  }

  @override
  void reconnect() {
    if (_closed || !_started || !_online) return;
    _setState(RealtimeState.reconnecting);
    _setState(RealtimeState.connected);
  }

  @override
  void offline() {
    if (_closed || !_online) return;
    _online = false;
    _setState(RealtimeState.paused);
  }

  @override
  void online() {
    if (_closed || _online) return;
    _online = true;
    if (_started) _setState(RealtimeState.connected);
  }

  @override
  void resume() => reconnect();

  @override
  void send(Object frame) {
    if (_state != RealtimeState.connected) {
      throw const RealtimeException(RealtimeFailure.connection);
    }
  }

  void emit(RealtimeMessage message) {
    if (_state == RealtimeState.connected) _messages.add(message);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _setState(RealtimeState.closed);
    _closed = true;
    await _states.close();
    await _messages.close();
    await _errors.close();
  }
}
