import 'dart:async';

import 'realtime_connection.dart';

/// A backend-neutral event. IDs must be stable and unique within a client scope.
final class NimvelloRealtimeMessage {
  const NimvelloRealtimeMessage({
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

abstract interface class NimvelloRealtimeCheckpointStore {
  Future<String?> read(String scope);
  Future<void> write(String scope, String cursor);
}

abstract interface class NimvelloRealtimeReconciler {
  /// Returns complete, ordered history after [cursor], with a cursor per event.
  /// The adapter owns pagination and retention.
  Future<List<NimvelloRealtimeMessage>> fetchAfter({
    required String scope,
    required String? cursor,
  });
}

/// Safe categories only; callback exceptions and application data are omitted.
enum NimvelloRealtimeClientFailure {
  transport,
  subscription,
  recovery,
  delivery,
  overflow,
}

/// Serial history/live delivery over one exclusively owned connection.
///
/// [accept] completes only after the application has durably accepted the event,
/// including an already-applied ID. Throwing stops delivery until the next
/// connected session. Use durable application deduplication across restarts.
/// [decode] returns null for protocol control frames and throws for invalid data.
/// Live delivery never checkpoints: only ordered history proves cursor coverage.
class NimvelloRealtimeClient {
  NimvelloRealtimeClient({
    required this.connection,
    required this.scope,
    required this.checkpoints,
    required this.reconciler,
    required this.decode,
    required this.accept,
    this.onSubscribe,
    this.onUnsubscribe,
    this.deduplicationCapacity = 1024,
    this.maxPendingFrames = 256,
  }) {
    if (scope.isEmpty || deduplicationCapacity < 1 || maxPendingFrames < 1) {
      throw ArgumentError('A scope and positive client limits are required.');
    }
    _stateSubscription = connection.states.listen(_onState);
    _frameSubscription = connection.messages.listen(_onFrame);
    _errorSubscription = connection.errors.listen((_) {
      if (!_closed) _errors.add(NimvelloRealtimeClientFailure.transport);
    });
    _onState(connection.state);
  }

  final NimvelloRealtimeConnection connection;
  final String scope;
  final NimvelloRealtimeCheckpointStore checkpoints;
  final NimvelloRealtimeReconciler reconciler;
  final NimvelloRealtimeMessage? Function(Object frame) decode;
  final Future<void> Function(NimvelloRealtimeMessage message) accept;

  /// Completes when the server has accepted the subscription, if applicable.
  final Future<void> Function(String topic, Map<String, Object?> parameters)?
  onSubscribe;
  final Future<void> Function(String topic)? onUnsubscribe;
  final int deduplicationCapacity;
  final int maxPendingFrames;
  final _accepted = <String>{};
  final _subscriptions = <String, Map<String, Object?>>{};
  final _errors = StreamController<NimvelloRealtimeClientFailure>.broadcast();
  late final StreamSubscription<NimvelloRealtimeState> _stateSubscription;
  late final StreamSubscription<Object> _frameSubscription;
  late final StreamSubscription<NimvelloRealtimeFailure> _errorSubscription;
  Future<void> _work = Future.value();
  Future<void> _subscriptionQueue = Future.value();
  Future<void>? _closing;
  NimvelloRealtimeState? _observedState;
  int _generation = 0, _pending = 0;
  int _subscriptionVersion = 0;
  bool _closed = false, _failed = false;

  NimvelloRealtimeState get state => connection.state;
  Stream<NimvelloRealtimeState> get states => connection.states;
  Stream<NimvelloRealtimeClientFailure> get errors => _errors.stream;

  /// Registers a topic immediately. Parameters are copied shallowly.
  Future<void> subscribe(
    String topic, {
    Map<String, Object?> parameters = const {},
  }) {
    if (_closed) throw StateError('Realtime client is closed.');
    if (topic.isEmpty) throw ArgumentError.value(topic, 'topic');
    if (onSubscribe == null || onUnsubscribe == null) {
      throw StateError('Subscription callbacks are required.');
    }
    if (_subscriptions.containsKey(topic)) {
      throw StateError('Topic is already subscribed.');
    }
    final copy = Map<String, Object?>.unmodifiable(parameters);
    _subscriptions[topic] = copy;
    _subscriptionVersion++;
    return _subscriptionWork(() => onSubscribe!(topic, copy));
  }

  /// Removes a topic immediately so it will not be restored on reconnect.
  Future<void> unsubscribe(String topic) {
    if (_closed) throw StateError('Realtime client is closed.');
    if (topic.isEmpty) throw ArgumentError.value(topic, 'topic');
    if (_subscriptions.remove(topic) == null) return Future.value();
    _subscriptionVersion++;
    return _subscriptionWork(() => onUnsubscribe!(topic));
  }

  Future<void> _subscriptionWork(Future<void> Function() callback) {
    if (_observedState != NimvelloRealtimeState.connected) {
      return Future.value();
    }
    final generation = _generation;
    if (!_active(generation)) return Future.value();
    final result = Completer<void>();
    _subscriptionQueue = _subscriptionQueue.then((_) async {
      try {
        if (_active(generation)) await callback();
        result.complete();
      } catch (error, stack) {
        _fail(generation, NimvelloRealtimeClientFailure.subscription);
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  void connect() => connection.connect();
  void reconnect() => connection.reconnect();
  void offline() => connection.offline();
  void online() => connection.online();
  void resume() => connection.resume();

  void _onState(NimvelloRealtimeState state) {
    if (_closed || state == _observedState) return;
    _observedState = state;
    final generation = ++_generation;
    _failed = false;
    if (state == NimvelloRealtimeState.connected) {
      final subscriptions = Map.of(_subscriptions);
      _subscriptionQueue = _subscriptionQueue.then((_) async {
        if (!_active(generation)) return;
        try {
          for (final entry in subscriptions.entries) {
            if (!_active(generation)) return;
            await onSubscribe!(entry.key, entry.value);
          }
        } catch (_) {
          _fail(generation, NimvelloRealtimeClientFailure.subscription);
        }
      });
      _work = _work.then((_) async {
        await _subscriptionsReady();
        if (!_active(generation)) return;
        try {
          final cursor = await checkpoints.read(scope);
          while (_active(generation)) {
            await _subscriptionsReady();
            if (!_active(generation)) return;
            final version = _subscriptionVersion;
            final history = await reconciler.fetchAfter(
              scope: scope,
              cursor: cursor,
            );
            if (!_active(generation)) return;
            if (version != _subscriptionVersion) continue;
            final cursors = <String?>{cursor};
            for (final message in history) {
              if (!_active(generation)) return;
              if (version != _subscriptionVersion) break;
              if (message.cursor == null || !cursors.add(message.cursor)) {
                throw const FormatException('History must advance its cursor.');
              }
              await _deliver(message);
              if (!_active(generation)) return;
              if (version != _subscriptionVersion) break;
              await checkpoints.write(scope, message.cursor!);
            }
            if (version == _subscriptionVersion) break;
          }
        } catch (_) {
          _fail(generation, NimvelloRealtimeClientFailure.recovery);
        }
      });
    }
  }

  Future<void> _subscriptionsReady() async {
    Future<void> pending;
    do {
      pending = _subscriptionQueue;
      await pending;
    } while (!identical(pending, _subscriptionQueue));
  }

  void _onFrame(Object frame) {
    // State streams need not be synchronous with the transport's state getter.
    _onState(connection.state);
    final generation = _generation;
    if (!_active(generation)) return;
    if (_pending >= maxPendingFrames) {
      _fail(generation, NimvelloRealtimeClientFailure.overflow);
      return;
    }
    _pending++;
    _work = _work.then((_) async {
      try {
        await _subscriptionsReady();
        if (!_active(generation)) return;
        final message = decode(frame);
        if (!_active(generation)) return;
        if (message != null) await _deliver(message);
      } catch (_) {
        _fail(generation, NimvelloRealtimeClientFailure.delivery);
      } finally {
        _pending--;
      }
    });
  }

  Future<void> _deliver(NimvelloRealtimeMessage message) async {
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
      connection.state == NimvelloRealtimeState.connected;

  void _fail(int generation, NimvelloRealtimeClientFailure failure) {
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
