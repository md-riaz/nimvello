import 'dart:async';

import 'package:velora_realtime/velora_realtime.dart';

import '../diagnostics/diagnostics_log.dart';

/// An isolated, in-memory demonstration of the package's recovery client.
class RealtimeReadinessScenario
    implements VeloraRealtimeCheckpointStore, VeloraRealtimeReconciler {
  RealtimeReadinessScenario({
    required VeloraRealtimeConnection connection,
    required this.diagnostics,
    required Future<void> Function(String, Map<String, Object?>) subscribe,
    required Future<void> Function(String) unsubscribe,
  }) {
    client = VeloraRealtimeClient(
      connection: connection,
      scope: 'desktop-readiness',
      checkpoints: this,
      reconciler: this,
      decode: (frame) => frame as VeloraRealtimeMessage,
      accept: (message) async {
        acceptedIds.add(message.id);
        diagnostics.record('realtime-client', 'Accepted simulated event');
      },
      onSubscribe: subscribe,
      onUnsubscribe: unsubscribe,
    );
  }

  final ReadinessDiagnosticsLog diagnostics;
  late final VeloraRealtimeClient client;
  final List<VeloraRealtimeMessage> history = [];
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
  Future<List<VeloraRealtimeMessage>> fetchAfter({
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
class SimulatedPackageConnection implements VeloraRealtimeConnection {
  final _states = StreamController<VeloraRealtimeState>.broadcast(sync: true);
  final _messages = StreamController<Object>.broadcast(sync: true);
  final _errors = StreamController<VeloraRealtimeFailure>.broadcast(sync: true);
  VeloraRealtimeState _state = VeloraRealtimeState.disconnected;
  bool _started = false;
  bool _online = true;
  bool _closed = false;

  @override
  VeloraRealtimeState get state => _state;
  @override
  Stream<VeloraRealtimeState> get states => _states.stream;
  @override
  Stream<Object> get messages => _messages.stream;
  @override
  Stream<VeloraRealtimeFailure> get errors => _errors.stream;

  void _setState(VeloraRealtimeState state) {
    if (_closed || _state == state) return;
    _state = state;
    _states.add(state);
  }

  @override
  void connect() {
    if (_closed || _started) return;
    _started = true;
    _setState(
      _online ? VeloraRealtimeState.connected : VeloraRealtimeState.paused,
    );
  }

  @override
  void reconnect() {
    if (_closed || !_started || !_online) return;
    _setState(VeloraRealtimeState.reconnecting);
    _setState(VeloraRealtimeState.connected);
  }

  @override
  void offline() {
    if (_closed || !_online) return;
    _online = false;
    _setState(VeloraRealtimeState.paused);
  }

  @override
  void online() {
    if (_closed || _online) return;
    _online = true;
    if (_started) _setState(VeloraRealtimeState.connected);
  }

  @override
  void resume() => reconnect();

  @override
  void send(Object frame) {
    if (_state != VeloraRealtimeState.connected) {
      throw StateError('Disconnected');
    }
  }

  void emit(VeloraRealtimeMessage message) {
    if (_state == VeloraRealtimeState.connected) _messages.add(message);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _setState(VeloraRealtimeState.closed);
    _closed = true;
    await _states.close();
    await _messages.close();
    await _errors.close();
  }
}
