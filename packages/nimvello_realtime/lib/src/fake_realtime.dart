import 'dart:async';

import 'realtime.dart';
import 'realtime_connection.dart';

/// A [Realtime] that opens no socket.
///
/// ```dart
/// final realtime = FakeRealtime();
/// await Nimvello.testBoot(
///   plugins: [NimvelloRealtimePlugin(realtime: realtime)],
/// );
/// ```
class FakeRealtime implements Realtime {
  /// The connections that were asked for, in order.
  final connections = <FakeRealtimeConnection>[];

  @override
  FakeRealtimeConnection connection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int? maxAttempts,
    RealtimeHeartbeat? heartbeat,
  }) {
    final connection = FakeRealtimeConnection(
      endpoint: endpoint,
      tokenProvider: tokenProvider,
    );
    connections.add(connection);
    return connection;
  }
}

/// A [RealtimeConnection] that the test drives: [open] accepts it, [receive]
/// delivers a frame and [fail] reports a failure.
class FakeRealtimeConnection implements RealtimeConnection {
  FakeRealtimeConnection({Uri? endpoint, this.tokenProvider})
    : endpoint = endpoint ?? Uri.parse('ws://localhost');

  final Uri endpoint;

  /// Kept for the test to call. The fake asks for no token.
  final FutureOr<String?> Function()? tokenProvider;

  /// The frames that were sent, in order.
  final sent = <Object>[];

  final _states = StreamController<RealtimeState>.broadcast();
  final _messages = StreamController<Object>.broadcast();
  final _errors = StreamController<RealtimeFailure>.broadcast();
  var _state = RealtimeState.disconnected;
  bool _started = false, _online = true, _terminal = false;

  @override
  RealtimeState get state => _state;
  @override
  Stream<RealtimeState> get states => _states.stream;
  @override
  Stream<Object> get messages => _messages.stream;
  @override
  Stream<RealtimeFailure> get errors => _errors.stream;

  /// The server accepts the attempt that is running.
  void open() {
    if (_started && _online) _setState(RealtimeState.connected);
  }

  /// A frame arrives. It is dropped unless connected.
  void receive(Object frame) {
    if (_state == RealtimeState.connected) _messages.add(frame);
  }

  /// Reports [failure]. [RealtimeFailure.unauthorized] and
  /// [RealtimeFailure.retryLimit] end the connection, as they do a real one.
  void fail(RealtimeFailure failure) {
    if (_terminal) return;
    final end = switch (failure) {
      RealtimeFailure.unauthorized => RealtimeState.unauthorized,
      RealtimeFailure.retryLimit => RealtimeState.closed,
      RealtimeFailure.connection || RealtimeFailure.protocol => null,
    };
    if (end != null) {
      _setState(end);
      _terminal = true;
    }
    _errors.add(failure);
  }

  @override
  void connect() {
    if (_terminal || _started) return;
    _started = true;
    _setState(_online ? RealtimeState.connecting : RealtimeState.paused);
  }

  @override
  void reconnect() {
    if (_terminal || !_started) return;
    _setState(_online ? RealtimeState.reconnecting : RealtimeState.paused);
  }

  @override
  void offline() {
    if (_terminal || !_online) return;
    _online = false;
    _setState(RealtimeState.paused);
  }

  @override
  void online() {
    if (_terminal || _online) return;
    _online = true;
    _setState(
      _started ? RealtimeState.reconnecting : RealtimeState.disconnected,
    );
  }

  @override
  void resume() {
    if (_online) reconnect();
  }

  @override
  void send(Object frame) {
    if (_state != RealtimeState.connected) {
      throw const RealtimeException(RealtimeFailure.connection);
    }
    sent.add(frame);
  }

  @override
  Future<void> close() async {
    if (_state != RealtimeState.unauthorized) _setState(RealtimeState.closed);
    _terminal = true;
    // A stream nobody listened to never reports that it is done.
    unawaited(_states.close());
    unawaited(_messages.close());
    unawaited(_errors.close());
  }

  void _setState(RealtimeState next) {
    if (_terminal || _state == next) return;
    _state = next;
    _states.add(next);
  }
}
