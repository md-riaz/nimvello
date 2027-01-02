import 'dart:async';
import 'dart:convert';

import 'package:nimvello_core/nimvello_core.dart';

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

/// A realtime operation that failed, as one of the safe categories. It carries
/// no cause, so that no endpoint or credential reaches a log.
final class RealtimeException implements FailureSource {
  const RealtimeException(this.failure);

  final RealtimeFailure failure;

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) => switch (failure) {
    RealtimeFailure.unauthorized => UnauthorizedFailure(this, stackTrace),
    RealtimeFailure.protocol => UnexpectedFailure(this, stackTrace),
    RealtimeFailure.connection ||
    RealtimeFailure.retryLimit => NetworkFailure(this, stackTrace),
  };

  @override
  String toString() => 'Realtime ${failure.name} failure';
}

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

  /// Sends only while connected. Does not queue or acknowledge. Throws a
  /// [RealtimeException] when the frame cannot be sent.
  void send(Object frame);

  /// Terminal and idempotent. Construct a new connection after terminal failure.
  Future<void> close();
}
