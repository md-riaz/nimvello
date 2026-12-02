import 'dart:async';

import 'package:resilient_ws/resilient_ws.dart' as ws;

import 'realtime_connection.dart';

/// Internal adapter. The connector is a dependency test seam, not a public API.
final class LiveConnection implements VeloraRealtimeConnection {
  LiveConnection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int maxAttempts = 5,
    VeloraRealtimeHeartbeat? heartbeat,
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
    if (maxAttempts < 1) throw ArgumentError('maxAttempts must be positive.');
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
              ? VeloraRealtimeState.unauthorized
              : VeloraRealtimeState.closed,
        );
      } else if (!_terminal && _online) {
        _setState(switch (_socket.state) {
          ws.ConnectionStatus.idle => VeloraRealtimeState.disconnected,
          ws.ConnectionStatus.connecting => VeloraRealtimeState.connecting,
          ws.ConnectionStatus.open => VeloraRealtimeState.connected,
          ws.ConnectionStatus.reconnecting => VeloraRealtimeState.reconnecting,
          ws.ConnectionStatus.closed => VeloraRealtimeState.closed,
        });
        if (_state == VeloraRealtimeState.connected) _resuming = false;
      }
    }, onDone: () => unawaited(_states.close()));
    _socket.errors.listen(
      (error) {
        if (error is VeloraRealtimeUnauthorized) {
          _unauthorized = true;
          _terminal = true;
          _setState(VeloraRealtimeState.unauthorized);
          unawaited(_socket.close());
        }
        _errors.add(switch (error) {
          VeloraRealtimeUnauthorized() => VeloraRealtimeFailure.unauthorized,
          ws.PermanentCloseException(:final code)
              when code == 4401 || code == 4403 =>
            VeloraRealtimeFailure.unauthorized,
          ws.RetryLimitExceededException() => VeloraRealtimeFailure.retryLimit,
          FormatException() => VeloraRealtimeFailure.protocol,
          _ => VeloraRealtimeFailure.connection,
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
  final _states = StreamController<VeloraRealtimeState>.broadcast();
  final _errors = StreamController<VeloraRealtimeFailure>.broadcast();
  var _state = VeloraRealtimeState.disconnected;
  bool _online = true, _started = false, _terminal = false;
  bool _unauthorized = false, _resuming = false;
  Future<void>? _closing;

  @override
  VeloraRealtimeState get state => _state;
  @override
  Stream<VeloraRealtimeState> get states => _states.stream;
  @override
  Stream<Object> get messages => _socket.messages.where(
    (_) => !_terminal && _online && _socket.state == ws.ConnectionStatus.open,
  );
  @override
  Stream<VeloraRealtimeFailure> get errors => _errors.stream;

  @override
  void connect() {
    if (_terminal || _started) return;
    _started = true;
    _setState(
      _online ? VeloraRealtimeState.connecting : VeloraRealtimeState.paused,
    );
    _socket.connect();
  }

  @override
  void reconnect() {
    if (_terminal || !_started) return;
    _setState(
      _online ? VeloraRealtimeState.reconnecting : VeloraRealtimeState.paused,
    );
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
    _setState(VeloraRealtimeState.paused);
  }

  @override
  void online() {
    if (_terminal || _online) return;
    _online = true;
    _network.add(true);
    _setState(
      _started
          ? VeloraRealtimeState.reconnecting
          : VeloraRealtimeState.disconnected,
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
      throw StateError('Realtime connection is not connected.');
    }
    const _Frames().encode(frame);
    try {
      _socket.send(frame);
    } on Object {
      throw StateError('Realtime send failed.');
    }
  }

  @override
  Future<void> close() {
    _terminal = true;
    if (!_unauthorized && _state != VeloraRealtimeState.unauthorized) {
      _setState(VeloraRealtimeState.closed);
    }
    return _closing ??= _socket.close();
  }

  void _setState(VeloraRealtimeState value) {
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
