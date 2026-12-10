import 'dart:async';
import 'dart:convert';

import 'live_connection.dart';

enum RealtimeState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  paused,
  unauthorized,
  closed,
}

/// Fixed categories only: never contains endpoints, credentials or server text.
enum RealtimeFailure { connection, unauthorized, retryLimit, protocol }

/// A credential provider can explicitly reject a session without retrying.
final class RealtimeUnauthorized implements Exception {
  const RealtimeUnauthorized();
}

/// Application-level ping/pong settings for idle-dead-connection detection.
final class RealtimeHeartbeat {
  RealtimeHeartbeat({
    this.interval = const Duration(seconds: 25),
    this.timeout = const Duration(seconds: 10),
    this.ping = defaultPing,
    this.isPong = defaultIsPong,
  }) {
    if (interval <= Duration.zero || timeout <= Duration.zero) {
      throw ArgumentError('Heartbeat interval and timeout must be positive.');
    }
  }

  final Duration interval;
  final Duration timeout;
  final Object Function() ping;
  final bool Function(Object? frame) isPong;

  static Object defaultPing() => '{"type":"ping"}';

  static bool defaultIsPong(Object? frame) {
    if (frame is! String || !frame.contains('pong')) return false;
    try {
      final decoded = jsonDecode(frame);
      return decoded is Map && decoded['type'] == 'pong';
    } on FormatException {
      return false;
    }
  }
}

/// Raw WebSocket transport; application protocols and recovery stay in the host.
abstract interface class RealtimeConnection {
  /// Nothing connects until [connect]. Bearer headers require a native platform.
  /// [tokenProvider] runs before every attempt, including automatic retries.
  factory RealtimeConnection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int maxAttempts,
    RealtimeHeartbeat? heartbeat,
  }) = LiveConnection;

  RealtimeState get state;

  /// Broadcast changes, without replay. Read [state] for the current value.
  Stream<RealtimeState> get states;

  /// String or `List<int>` frames. No decoding, buffering or replay guarantee.
  Stream<Object> get messages;
  Stream<RealtimeFailure> get errors;

  void connect();

  /// Forces fresh credentials and a fresh socket, including during an attempt.
  /// Does nothing until the first explicit [connect].
  void reconnect();

  /// Invalidates the socket and pauses attempts until [online].
  void offline();
  void online();

  /// Forces a fresh socket. Concurrent resume signals coalesce; stays offline.
  void resume();

  /// Sends only while connected; throws otherwise. Does not queue or acknowledge.
  void send(Object frame);

  /// Terminal and idempotent. Construct a new connection after terminal failure.
  Future<void> close();
}

typedef NimvelloRealtimeState = RealtimeState;
typedef NimvelloRealtimeFailure = RealtimeFailure;
typedef NimvelloRealtimeUnauthorized = RealtimeUnauthorized;
typedef NimvelloRealtimeHeartbeat = RealtimeHeartbeat;
typedef NimvelloRealtimeConnection = RealtimeConnection;
