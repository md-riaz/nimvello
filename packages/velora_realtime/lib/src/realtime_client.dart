import 'dart:async';

import 'realtime_connection.dart';

/// A backend-neutral event. IDs must be stable and unique within a client scope.
final class VeloraRealtimeMessage {
  const VeloraRealtimeMessage({
    required this.id,
    required this.topic,
    required this.data,
    this.cursor,
  });

  final String id;
  final String topic;
  final Map<String, Object?> data;
  final String? cursor;
}

abstract interface class VeloraRealtimeCheckpointStore {
  Future<String?> read(String scope);
  Future<void> write(String scope, String cursor);
}

abstract interface class VeloraRealtimeReconciler {
  /// Returns complete, ordered history after [cursor], with a cursor per event.
  /// The adapter owns pagination, retention, and subscription readiness.
  Future<List<VeloraRealtimeMessage>> fetchAfter({
    required String scope,
    required String? cursor,
  });
}

/// Safe categories only; callback exceptions and application data are omitted.
enum VeloraRealtimeClientFailure { transport, recovery, delivery, overflow }

/// Serial history/live delivery over one exclusively owned connection.
///
/// [accept] completes only after the application has durably accepted the event,
/// including an already-applied ID. Throwing stops delivery until the next
/// connected session. Use durable application deduplication across restarts.
/// [decode] returns null for protocol control frames and throws for invalid data.
/// Live delivery never checkpoints: only ordered history proves cursor coverage.
class VeloraRealtimeClient {
  VeloraRealtimeClient({
    required this.connection,
    required this.scope,
    required this.checkpoints,
    required this.reconciler,
    required this.decode,
    required this.accept,
    this.deduplicationCapacity = 1024,
    this.maxPendingFrames = 256,
  }) {
    if (scope.isEmpty || deduplicationCapacity < 1 || maxPendingFrames < 1) {
      throw ArgumentError('A scope and positive client limits are required.');
    }
    _stateSubscription = connection.states.listen(_onState);
    _frameSubscription = connection.messages.listen(_onFrame);
    _errorSubscription = connection.errors.listen((_) {
      if (!_closed) _errors.add(VeloraRealtimeClientFailure.transport);
    });
    _onState(connection.state);
  }

  final VeloraRealtimeConnection connection;
  final String scope;
  final VeloraRealtimeCheckpointStore checkpoints;
  final VeloraRealtimeReconciler reconciler;
  final VeloraRealtimeMessage? Function(Object frame) decode;
  final Future<void> Function(VeloraRealtimeMessage message) accept;
  final int deduplicationCapacity;
  final int maxPendingFrames;
  final _accepted = <String>{};
  final _errors = StreamController<VeloraRealtimeClientFailure>.broadcast();
  late final StreamSubscription<VeloraRealtimeState> _stateSubscription;
  late final StreamSubscription<Object> _frameSubscription;
  late final StreamSubscription<VeloraRealtimeFailure> _errorSubscription;
  Future<void> _work = Future.value();
  Future<void>? _closing;
  VeloraRealtimeState? _observedState;
  int _generation = 0, _pending = 0;
  bool _closed = false, _failed = false;

  VeloraRealtimeState get state => connection.state;
  Stream<VeloraRealtimeState> get states => connection.states;
  Stream<VeloraRealtimeClientFailure> get errors => _errors.stream;

  void connect() => connection.connect();
  void reconnect() {
    connection.reconnect();
    _onState(connection.state);
  }

  void offline() {
    connection.offline();
    _onState(connection.state);
  }

  void online() => connection.online();
  void resume() {
    connection.resume();
    _onState(connection.state);
  }

  void _onState(VeloraRealtimeState state) {
    if (_closed || state == _observedState) return;
    _observedState = state;
    final generation = ++_generation;
    _failed = false;
    if (state == VeloraRealtimeState.connected) {
      _work = _work.then((_) async {
        if (!_active(generation)) return;
        try {
          final cursor = await checkpoints.read(scope);
          if (!_active(generation)) return;
          final history = await reconciler.fetchAfter(
            scope: scope,
            cursor: cursor,
          );
          if (!_active(generation)) return;
          final cursors = <String?>{cursor};
          for (final message in history) {
            if (!_active(generation)) return;
            if (message.cursor == null || !cursors.add(message.cursor)) {
              throw const FormatException('History must advance its cursor.');
            }
            await _deliver(message);
            if (!_active(generation)) return;
            await checkpoints.write(scope, message.cursor!);
          }
        } catch (_) {
          _fail(generation, VeloraRealtimeClientFailure.recovery);
        }
      });
    }
  }

  void _onFrame(Object frame) {
    // State streams need not be synchronous with the transport's state getter.
    _onState(connection.state);
    final generation = _generation;
    if (!_active(generation)) return;
    if (_pending >= maxPendingFrames) {
      _fail(generation, VeloraRealtimeClientFailure.overflow);
      return;
    }
    _pending++;
    _work = _work.then((_) async {
      try {
        if (!_active(generation)) return;
        final message = decode(frame);
        if (!_active(generation)) return;
        if (message != null) await _deliver(message);
      } catch (_) {
        _fail(generation, VeloraRealtimeClientFailure.delivery);
      } finally {
        _pending--;
      }
    });
  }

  Future<void> _deliver(VeloraRealtimeMessage message) async {
    if (message.id.isEmpty || message.topic.isEmpty) {
      throw const FormatException('An event ID and topic are required.');
    }
    if (_accepted.contains(message.id)) return;
    await accept(message);
    // Remember accepted work even if a lifecycle signal arrived during delivery.
    _accepted.add(message.id);
    // shortcut: bounded in-memory IDs; use app storage uniqueness for older replay or restart.
    if (_accepted.length > deduplicationCapacity) {
      _accepted.remove(_accepted.first);
    }
  }

  bool _active(int generation) =>
      !_closed &&
      !_failed &&
      generation == _generation &&
      connection.state == VeloraRealtimeState.connected;

  void _fail(int generation, VeloraRealtimeClientFailure failure) {
    if (!_active(generation)) return;
    _failed = true;
    _errors.add(failure);
  }

  /// Stops new callbacks immediately and closes the owned transport/listeners.
  /// In-flight callbacks cannot be cancelled and may settle after this returns.
  Future<void> close() {
    if (_closing != null) return _closing!;
    final completion = Completer<void>();
    _closing = completion.future;
    _closed = true;
    _generation++;
    completion.complete(_close());
    return completion.future;
  }

  Future<void> _close() async {
    await Future.wait([
      _stateSubscription.cancel(),
      _frameSubscription.cancel(),
      _errorSubscription.cancel(),
      connection.close(),
    ]);
    await _errors.close();
  }
}
