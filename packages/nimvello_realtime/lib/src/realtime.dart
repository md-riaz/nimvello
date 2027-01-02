import 'dart:async';

import 'live_connection.dart';
import 'realtime_connection.dart';

/// Opens live connections. `NimvelloRealtime.realtime` returns it.
abstract interface class Realtime {
  /// A connection to [endpoint]. Nothing connects until
  /// [RealtimeConnection.connect]. Bearer headers require a native platform.
  /// [tokenProvider] runs before every attempt, including automatic retries.
  /// The caller owns the connection and closes it.
  RealtimeConnection connection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int? maxAttempts,
    RealtimeHeartbeat? heartbeat,
  });
}

/// The [Realtime] of WebSockets.
///
/// [NimvelloRealtimePlugin] registers one. Construct it yourself only where
/// there is no booted app, such as a background isolate.
final class WebSocketRealtime implements Realtime {
  const WebSocketRealtime();

  @override
  RealtimeConnection connection({
    required Uri endpoint,
    FutureOr<String?> Function()? tokenProvider,
    int? maxAttempts,
    RealtimeHeartbeat? heartbeat,
  }) => LiveConnection(
    endpoint: endpoint,
    tokenProvider: tokenProvider,
    maxAttempts: maxAttempts,
    heartbeat: heartbeat,
  );
}
