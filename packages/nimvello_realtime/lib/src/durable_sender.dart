import 'dart:async';

import 'realtime_connection.dart';

// Public named parameters intentionally initialize private implementation fields.
// ignore_for_file: prefer_initializing_formals

final class DurableRealtimeMutation {
  DurableRealtimeMutation({
    required this.scope,
    required this.id,
    required Object payload,
  }) : payload = _immutableFrame(payload) {
    if (scope.isEmpty || id.isEmpty) {
      throw ArgumentError('Mutation scope and id must not be empty.');
    }
  }

  final String scope;
  final String id;
  final Object payload;
}

final class RealtimeCommitAck {
  const RealtimeCommitAck({required this.scope, required this.id});

  final String scope;
  final String id;
}

/// Atomic persistence for outgoing realtime mutations.
///
/// [add] durably commits the complete record and rejects duplicate scope/id
/// pairs. [readOldest] returns scoped FIFO order. [remove] deletes only the
/// exact pair.
abstract interface class DurableRealtimeStore {
  Future<void> add(DurableRealtimeMutation mutation);

  Future<DurableRealtimeMutation?> readOldest(String scope);

  Future<void> remove({required String scope, required String id});
}

enum DurableRealtimeSenderFailure { store, protocol, transport }

/// Opt-in durable outgoing delivery over a raw realtime connection.
///
/// Only one mutation is in flight. Matching server commit acknowledgement is
/// required before removal. Reconnects resend the same persisted id/payload;
/// the backend must deduplicate the id within its scope.
final class DurableRealtimeSender {
  DurableRealtimeSender({
    required RealtimeConnection connection,
    required DurableRealtimeStore store,
    required String Function() createId,
    required Object Function(DurableRealtimeMutation mutation) encode,
    required RealtimeCommitAck? Function(Object frame) decodeAck,
  }) : _connection = connection,
       _store = store,
       _createId = createId,
       _encode = encode,
       _decodeAck = decodeAck {
    _stateSubscription = _connection.states.listen(_onState);
    _messageSubscription = _connection.messages.listen(_onMessage);
  }

  final RealtimeConnection _connection;
  final DurableRealtimeStore _store;
  final String Function() _createId;
  final Object Function(DurableRealtimeMutation mutation) _encode;
  final RealtimeCommitAck? Function(Object frame) _decodeAck;
  final _errors = StreamController<DurableRealtimeSenderFailure>.broadcast();

  late final StreamSubscription<RealtimeState> _stateSubscription;
  late final StreamSubscription<Object> _messageSubscription;
  Future<void> _tail = Future<void>.value();
  DurableRealtimeMutation? _inFlight;
  String? _scope;
  int _generation = 0;
  int _connectionGeneration = 0;
  int? _sentConnectionGeneration;
  bool _committed = false;
  bool _closed = false;
  Future<void>? _closeFuture;

  Stream<DurableRealtimeSenderFailure> get errors => _errors.stream;

  /// Activates one account/tenant scope. Call [stop] before changing scope.
  Future<void> start(String scope) => _queue(() async {
    if (_closed) throw StateError('The durable sender is closed.');
    if (_scope != null) {
      throw StateError('Stop the active durable sender before starting.');
    }
    if (scope.isEmpty) throw ArgumentError.value(scope, 'scope');
    _scope = scope;
    _generation++;
    await _drive(_generation);
  });

  /// Persists an immutable frame before attempting any send.
  Future<String> enqueue(Object payload) {
    final immutablePayload = _immutableFrame(payload);
    return _queue(() async {
      final scope = _scope;
      if (_closed || scope == null) {
        throw StateError('Start the durable sender before enqueueing.');
      }
      final id = _createId();
      if (id.isEmpty) throw StateError('createId returned an empty id.');
      final mutation = DurableRealtimeMutation(
        scope: scope,
        id: id,
        payload: immutablePayload,
      );
      try {
        await _store.add(mutation);
      } catch (_) {
        _report(DurableRealtimeSenderFailure.store);
        rethrow;
      }
      await _drive(_generation);
      return id;
    });
  }

  /// Retries the oldest row, resending it until a commit ACK is received.
  Future<void> retry() => _queue(() {
    _sentConnectionGeneration = null;
    return _drive(_generation);
  });

  /// Fences callbacks and waits for sender work before scoped data cleanup.
  Future<void> stop() => _queue(_resetScope);

  void _resetScope() {
    _generation++;
    _scope = null;
    _inFlight = null;
    _sentConnectionGeneration = null;
    _committed = false;
  }

  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    await _queue(() {
      _closed = true;
      _resetScope();
    });
    await _stateSubscription.cancel();
    await _messageSubscription.cancel();
    // A paused app listener must not delay sender teardown.
    unawaited(_errors.close());
  }

  void _onState(RealtimeState state) {
    if (_closed || state != RealtimeState.connected) return;
    _connectionGeneration++;
    unawaited(_queue(() => _drive(_generation)));
  }

  void _onMessage(Object frame) {
    if (_closed) return;
    unawaited(
      _queue(() async {
        RealtimeCommitAck? ack;
        try {
          ack = _decodeAck(frame);
        } catch (_) {
          _report(DurableRealtimeSenderFailure.protocol);
          return;
        }
        final mutation = _inFlight;
        if (ack == null ||
            mutation == null ||
            ack.scope != _scope ||
            ack.scope != mutation.scope ||
            ack.id != mutation.id) {
          return;
        }
        _committed = true;
        await _drive(_generation);
      }),
    );
  }

  Future<void> _drive(int generation) async {
    final scope = _scope;
    if (_closed || scope == null || generation != _generation) return;

    if (_committed) {
      final mutation = _inFlight;
      if (mutation == null) return;
      try {
        await _store.remove(scope: mutation.scope, id: mutation.id);
      } catch (_) {
        _report(DurableRealtimeSenderFailure.store);
        return;
      }
      if (!_isCurrent(generation, scope)) return;
      _inFlight = null;
      _sentConnectionGeneration = null;
      _committed = false;
    }

    if (_inFlight == null) {
      try {
        _inFlight = await _store.readOldest(scope);
      } catch (_) {
        _report(DurableRealtimeSenderFailure.store);
        return;
      }
      if (!_isCurrent(generation, scope)) {
        _inFlight = null;
        return;
      }
    }

    final mutation = _inFlight;
    if (mutation == null ||
        _connection.state != RealtimeState.connected ||
        _sentConnectionGeneration == _connectionGeneration) {
      return;
    }

    Object frame;
    try {
      frame = _immutableFrame(_encode(mutation));
    } catch (_) {
      _report(DurableRealtimeSenderFailure.protocol);
      return;
    }
    try {
      _connection.send(frame);
      _sentConnectionGeneration = _connectionGeneration;
    } catch (_) {
      _report(DurableRealtimeSenderFailure.transport);
    }
  }

  bool _isCurrent(int generation, String scope) {
    return !_closed && generation == _generation && scope == _scope;
  }

  Future<T> _queue<T>(FutureOr<T> Function() action) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        result.complete(await action());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  void _report(DurableRealtimeSenderFailure failure) {
    if (!_errors.isClosed) _errors.add(failure);
  }
}

Object _immutableFrame(Object frame) {
  if (frame is String) return frame;
  if (frame is List<int>) return List<int>.unmodifiable(frame);
  throw ArgumentError.value(frame, 'frame', 'Expected String or List<int>.');
}

typedef NimvelloDurableRealtimeMutation = DurableRealtimeMutation;
typedef NimvelloRealtimeCommitAck = RealtimeCommitAck;
typedef NimvelloDurableRealtimeStore = DurableRealtimeStore;
typedef NimvelloDurableRealtimeSenderFailure = DurableRealtimeSenderFailure;
typedef NimvelloDurableRealtimeSender = DurableRealtimeSender;
