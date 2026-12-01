import 'dart:async';

import 'live_connection.dart';

enum VeloraRealtimeState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  paused,
  unauthorized,
  closed,
}

/// Fixed categories only: never contains endpoints, credentials or server text.
enum VeloraRealtimeFailure { connection, unauthorized, retryLimit, protocol }

/// A credential provider can explicitly reject a session without retrying.
final class VeloraRealtimeUnauthorized implements Exception {
  const VeloraRealtimeUnauthorized();
}

/// Raw WebSocket transport; application protocols and recovery stay in the host.
abstract interface class VeloraRealtimeConnection {
  /// Nothing connects until [connect]. Bearer headers require a native platform.
  /// [tokenProvider] runs before every attempt, including automatic retries.
  factory VeloraRealtimeConnection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int maxAttempts,
  }) = LiveConnection;

  VeloraRealtimeState get state;

  /// Broadcast changes, without replay. Read [state] for the current value.
  Stream<VeloraRealtimeState> get states;

  /// String or `List<int>` frames. No decoding, buffering or replay guarantee.
  Stream<Object> get messages;
  Stream<VeloraRealtimeFailure> get errors;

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
