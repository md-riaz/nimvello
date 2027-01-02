import 'dart:async';

import 'package:resilient_ws/resilient_ws.dart' as ws;

import 'realtime_connection.dart';

/// Internal adapter. The connector is a dependency test seam, not a public API.
final class LiveConnection implements RealtimeConnection {
  LiveConnection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int? maxAttempts,
    RealtimeHeartbeat? heartbeat,
    ws.WebSocketConnector? connector,
  }) {
    if (!{'ws', 'wss'}.contains(endpoint.scheme) ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty ||
        endpoint.hasFragment) {
      throw ArgumentError(
        'A ws/wss endpoint without user info or fragment is required.',
      );
    }
    if (maxAttempts != null && maxAttempts < 1) {
      throw ArgumentError('maxAttempts must be positive.');
    }
    _socket = ws.ResilientWebSocket<Object>(
      url: endpoint,
      codec: const _Frames(),
      tokenProvider: tokenProvider,
      tokenAuth: const ws.TokenAuth.header(),
      maxAttempts: maxAttempts,
      outboxCapacity: 0,
      heartbeat: heartbeat == null
          ? null
          : ws.Heartbeat(
              interval: heartbeat.interval,
              timeout: heartbeat.timeout,
              ping: () => const _Frames().encode(heartbeat.ping()),
              isPong: heartbeat.isPong,
            ),
      networkAvailable: _network.stream,
      connector: connector,
    );
    _socket.states.listen((_) {
      if (_socket.state == ws.ConnectionStatus.closed) {
        _terminal = true;
        _setState(
          _unauthorized || {4401, 4403}.contains(_socket.closeCode)
              ? RealtimeState.unauthorized
              : RealtimeState.closed,
        );
      } else if (!_terminal && _online) {
        _setState(switch (_socket.state) {
          ws.ConnectionStatus.idle => RealtimeState.disconnected,
          ws.ConnectionStatus.connecting => RealtimeState.connecting,
          ws.ConnectionStatus.open => RealtimeState.connected,
          ws.ConnectionStatus.reconnecting => RealtimeState.reconnecting,
          ws.ConnectionStatus.closed => RealtimeState.closed,
        });
        if (_state == RealtimeState.connected) _resuming = false;
      }
    }, onDone: () => unawaited(_states.close()));
    _socket.errors.listen(
      (error) {
        // An error without an open socket ends the attempt, so the next
        // resume() may start another one.
        if (_socket.state != ws.ConnectionStatus.open) _resuming = false;
        if (error is RealtimeUnauthorized) {
          _unauthorized = true;
          _terminal = true;
          _setState(RealtimeState.unauthorized);
          unawaited(_socket.close());
        }
        _errors.add(switch (error) {
          RealtimeUnauthorized() => RealtimeFailure.unauthorized,
          ws.PermanentCloseException(:final code)
              when code == 4401 || code == 4403 =>
            RealtimeFailure.unauthorized,
          ws.RetryLimitExceededException() => RealtimeFailure.retryLimit,
          FormatException() => RealtimeFailure.protocol,
          _ => RealtimeFailure.connection,
        });
      },
      onDone: () {
        unawaited(_errors.close());
        unawaited(_network.close());
      },
    );
  }

  late final ws.ResilientWebSocket<Object> _socket;
  final _network = StreamController<bool>.broadcast(sync: true);
  final _states = StreamController<RealtimeState>.broadcast();
  final _errors = StreamController<RealtimeFailure>.broadcast();
  var _state = RealtimeState.disconnected;
  bool _online = true, _started = false, _terminal = false;
  bool _unauthorized = false, _resuming = false;
  Future<void>? _closing;

  @override
  RealtimeState get state => _state;
  @override
  Stream<RealtimeState> get states => _states.stream;
  @override
  Stream<Object> get messages => _socket.messages.where(
    (_) => !_terminal && _online && _socket.state == ws.ConnectionStatus.open,
  );
  @override
  Stream<RealtimeFailure> get errors => _errors.stream;

  @override
  void connect() {
    if (_terminal || _started) return;
    _started = true;
    _setState(_online ? RealtimeState.connecting : RealtimeState.paused);
    _socket.connect();
  }

  @override
  void reconnect() {
    if (_terminal || !_started) return;
    _setState(_online ? RealtimeState.reconnecting : RealtimeState.paused);
    _socket.reconnect();
  }

  @override
  void offline() {
    if (_terminal || !_online) return;
    _online = false;
    _resuming = false;
    _network.add(false);
    if (_started) {
      // Drop stale/in-flight socket; dependency pauses retry.
      _socket.reconnect();
    }
    _setState(RealtimeState.paused);
  }

  @override
  void online() {
    if (_terminal || _online) return;
    _online = true;
    _network.add(true);
    _setState(
      _started ? RealtimeState.reconnecting : RealtimeState.disconnected,
    );
  }

  @override
  void resume() {
    if (_terminal || !_online || !_started || _resuming) return;
    _resuming = true;
    reconnect();
  }

  @override
  void send(Object frame) {
    if (_terminal || !_online || _socket.state != ws.ConnectionStatus.open) {
      throw const RealtimeException(RealtimeFailure.connection);
    }
    try {
      const _Frames().encode(frame);
    } on FormatException {
      throw const RealtimeException(RealtimeFailure.protocol);
    }
    try {
      _socket.send(frame);
    } on Object {
      throw const RealtimeException(RealtimeFailure.connection);
    }
  }

  @override
  Future<void> close() {
    _terminal = true;
    if (!_unauthorized && _state != RealtimeState.unauthorized) {
      _setState(RealtimeState.closed);
    }
    return _closing ??= _socket.close();
  }

  void _setState(RealtimeState value) {
    if (_state == value || _states.isClosed) return;
    _state = value;
    _states.add(value);
  }
}

final class _Frames implements ws.MessageCodec<Object> {
  const _Frames();
  @override
  Object encode(Object message) => decode(message);
  @override
  Object decode(Object? frame) {
    if (frame is String) return frame;
    if (frame is List<int> && frame.every((byte) => byte >= 0 && byte <= 255)) {
      return List<int>.unmodifiable(frame);
    }
    throw const FormatException('Expected a text or binary WebSocket frame.');
  }
}
