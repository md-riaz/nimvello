import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';
import 'package:nimvello_realtime/src/live_connection.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

import 'live_connection_test.dart' show FakeChannel;

RealtimeMessage event(String id) => RealtimeMessage(
  id: id,
  topic: 'events',
  data: const {},
  cursor: 'cursor/$id',
);

void main() {
  test('subscriptions restore once per connection and removal persists', () {
    fakeAsync((time) {
      final calls = <String>[];
      final harness = Harness(
        onSubscribe: (topic, parameters) async =>
            calls.add('$topic:$parameters'),
        onUnsubscribe: (topic) async => calls.add('remove:$topic'),
      );
      final parameters = <String, Object?>{'key': 1};
      unawaited(harness.client.subscribe('a', parameters: parameters));
      parameters['key'] = 2;
      harness.client.connect();
      time.flushMicrotasks();
      expect(calls, ['a:{key: 1}']);
      harness.socket.emit(RealtimeState.connected);
      unawaited(harness.client.subscribe('b'));
      time.flushMicrotasks();
      expect(calls, ['a:{key: 1}', 'b:{}']);
      unawaited(harness.client.unsubscribe('a'));
      time.flushMicrotasks();
      harness.client.reconnect();
      harness.socket.open();
      time.flushMicrotasks();
      expect(calls, ['a:{key: 1}', 'b:{}', 'remove:a', 'b:{}']);
      harness.client.offline();
      unawaited(harness.client.unsubscribe('b'));
      harness.client.online();
      harness.socket.open();
      time.flushMicrotasks();
      expect(calls, hasLength(4));
      harness.close(time);
    });
  });

  test('restoration readiness gates recovery and live frames', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      final harness = Harness(
        onSubscribe: (_, _) => gate.future,
        onUnsubscribe: (_) async {},
      );
      unawaited(harness.client.subscribe('a'));
      harness.client.connect();
      time.flushMicrotasks();
      harness.socket.frames.add('1');
      time.flushMicrotasks();
      expect(harness.history.calls, isEmpty);
      expect(harness.accepted, isEmpty);
      gate.complete();
      time.flushMicrotasks();
      expect(harness.history.calls, [null]);
      expect(harness.accepted, ['1']);
      harness.close(time);
    });
  });

  test('a topic added during restoration also gates recovery', () {
    fakeAsync((time) {
      final first = Completer<void>();
      final second = Completer<void>();
      final harness = Harness(
        onSubscribe: (topic, _) => topic == 'a' ? first.future : second.future,
        onUnsubscribe: (_) async {},
      );
      unawaited(harness.client.subscribe('a'));
      harness.client.connect();
      time.flushMicrotasks();
      unawaited(harness.client.subscribe('b'));
      first.complete();
      time.flushMicrotasks();
      expect(harness.history.calls, isEmpty);
      second.complete();
      time.flushMicrotasks();
      expect(harness.history.calls, [null]);
      harness.close(time);
    });
  });

  test('a topic added during history fetch restarts recovery', () {
    fakeAsync((time) {
      final gate = Completer<List<RealtimeMessage>>();
      final harness = Harness(
        onSubscribe: (_, _) async {},
        onUnsubscribe: (_) async {},
      );
      harness.history.fetch = (_) => harness.history.calls.length == 1
          ? gate.future
          : Future.value([event('history')]);
      harness.client.connect();
      time.flushMicrotasks();
      unawaited(harness.client.subscribe('new'));
      harness.socket.frames.add('live');
      time.flushMicrotasks();
      gate.complete([]);
      time.flushMicrotasks();
      expect(harness.history.calls, [null, null]);
      expect(harness.accepted, ['history', 'live']);
      harness.close(time);
    });
  });

  test('live frames wait for a connected subscription', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      final harness = Harness(
        onSubscribe: (_, _) => gate.future,
        onUnsubscribe: (_) async {},
      );
      harness.client.connect();
      time.flushMicrotasks();
      unawaited(harness.client.subscribe('new'));
      harness.socket.frames.add('live');
      time.flushMicrotasks();
      expect(harness.accepted, isEmpty);
      gate.complete();
      time.flushMicrotasks();
      expect(harness.accepted, ['live']);
      harness.close(time);
    });
  });

  test('delayed state events do not duplicate or skip subscriptions', () {
    fakeAsync((time) {
      final socket = FakeConnection(sync: false);
      final calls = <String>[];
      final history = History();
      final client = RealtimeClient(
        connection: socket,
        scope: 'session',
        checkpoints: Store(),
        reconciler: history,
        decode: (_) => null,
        accept: (_) async {},
        onSubscribe: (topic, _) async => calls.add(topic),
        onUnsubscribe: (_) async {},
      );
      unawaited(client.subscribe('restored'));
      socket.emit(RealtimeState.reconnecting);
      socket.state = RealtimeState.connected;
      unawaited(client.subscribe('explicit'));
      socket.emit(RealtimeState.connected);
      time.flushMicrotasks();
      expect(calls, ['restored', 'explicit']);
      expect(history.calls, [null]);
      unawaited(client.close());
      time.flushMicrotasks();
    });
  });

  test('fast async reconnect does not collapse connected transitions', () {
    fakeAsync((time) {
      final socket = FakeConnection(sync: false);
      final calls = <String>[];
      final history = History();
      final client = RealtimeClient(
        connection: socket,
        scope: 'session',
        checkpoints: Store(),
        reconciler: history,
        decode: (_) => null,
        accept: (_) async {},
        onSubscribe: (topic, _) async => calls.add(topic),
        onUnsubscribe: (_) async {},
      );
      unawaited(client.subscribe('room'));
      socket.emit(RealtimeState.connected);
      time.flushMicrotasks();
      expect(calls, ['room']);
      expect(history.calls, [null]);

      // Emit reconnecting then connected before async events flush.
      socket.emit(RealtimeState.reconnecting);
      socket.emit(RealtimeState.connected);
      time.flushMicrotasks();
      expect(calls, ['room', 'room']);
      expect(history.calls, [null, null]);

      unawaited(client.close());
      time.flushMicrotasks();
    });
  });

  test('failed restoration stops recovery and retries on reconnect', () {
    fakeAsync((time) {
      var fail = true;
      final harness = Harness(
        onSubscribe: (_, _) async {
          if (fail) throw StateError('private');
        },
        onUnsubscribe: (_) async {},
      );
      unawaited(harness.client.subscribe('a'));
      harness.client.connect();
      time.flushMicrotasks();
      expect(harness.history.calls, isEmpty);
      expect(harness.errors, [RealtimeClientFailure.subscription]);
      fail = false;
      harness.client.reconnect();
      harness.socket.open();
      time.flushMicrotasks();
      expect(harness.history.calls, [null]);
      harness.close(time);
    });
  });

  test('subscription input and duplicate topics are validated', () {
    fakeAsync((time) {
      final harness = Harness(
        onSubscribe: (_, _) async {},
        onUnsubscribe: (_) async {},
      );
      expect(() => harness.client.subscribe(''), throwsArgumentError);
      unawaited(harness.client.subscribe('a'));
      expect(() => harness.client.subscribe('a'), throwsStateError);
      harness.close(time);
      expect(() => harness.client.subscribe('b'), throwsStateError);
    });
  });
  for (final signal in ['offline', 'reconnect', 'close']) {
    test('decoder-triggered $signal fences acceptance and queued frames', () {
      fakeAsync((time) {
        late final Harness harness;
        final decoded = <Object>[];
        harness = Harness(
          decode: (frame) {
            decoded.add(frame);
            switch (signal) {
              case 'offline':
                harness.client.offline();
              case 'reconnect':
                harness.client.reconnect();
                harness.socket.open();
              case 'close':
                unawaited(harness.client.close());
            }
            return event(frame as String);
          },
        );
        harness.client.connect();
        time.flushMicrotasks();
        harness.socket.frames.add('1');
        harness.socket.frames.add('2');
        time.flushMicrotasks();
        expect(decoded, ['1']);
        expect(harness.accepted, isEmpty);
        expect(harness.store.writes, isEmpty);
        expect(harness.errors, isEmpty);
        if (signal != 'close') {
          harness.history.events = [event('1'), event('2')];
          harness.client.reconnect();
          harness.socket.open();
          time.flushMicrotasks();
          expect(harness.accepted, ['1', '2']);
          expect(harness.store.writes, ['cursor/1', 'cursor/2']);
        }
        harness.close(time);
      });
    });
  }

  test(
    'close shares its completion during synchronous cancellation reentry',
    () async {
      final harness = Harness();
      Future<void>? reentrant;
      harness.socket.changes.onCancel = () {
        reentrant = harness.client.close();
      };
      final listener = harness.client.errors.listen((_) {});
      listener.pause();
      final first = harness.client.close();
      expect(identical(first, reentrant), isTrue);
      expect(identical(first, harness.client.close()), isTrue);
      expect(harness.socket.closes, 1);
      listener.resume();
      await first.timeout(const Duration(seconds: 5));
      expect(identical(first, harness.client.close()), isTrue);
      expect(harness.socket.closes, 1);
      expect(harness.socket.frames.hasListener, isFalse);
      expect(harness.socket.changes.hasListener, isFalse);
      expect(harness.socket.failures.hasListener, isFalse);
    },
  );

  test('live acceptance failure cannot skip history on reconnect', () {
    fakeAsync((time) {
      var reject = true;
      final applied = <String>[];
      final harness = Harness(
        accept: (message) async {
          if (reject) throw StateError('private acceptance error');
          applied.add(message.id);
        },
      );
      harness.client.connect();
      time.flushMicrotasks();
      harness.socket.frames.add('1');
      harness.socket.frames.add('2');
      time.flushMicrotasks();
      expect(applied, isEmpty);
      expect(harness.store.cursor, isNull);
      expect(harness.errors, [RealtimeClientFailure.delivery]);
      reject = false;
      harness.history.events = [event('1'), event('2')];
      harness.client.reconnect();
      harness.socket.open();
      time.flushMicrotasks();
      expect(applied, ['1', '2']);
      expect(harness.store.cursor, 'cursor/2');
      harness.close(time);
    });
  });

  test('new client resumes durable cursor and delegates replay uniqueness', () {
    fakeAsync((time) {
      final store = Store()..failWrite = true;
      final history = History()..events = [event('1')];
      final durableIds = <String>{};
      var effects = 0;
      RealtimeClient create() => RealtimeClient(
        connection: FakeConnection(),
        scope: 'session',
        checkpoints: store,
        reconciler: history,
        decode: (frame) => event(frame as String),
        accept: (message) async {
          if (durableIds.add(message.id)) effects++;
        },
      );
      final first = create()..connect();
      time.flushMicrotasks();
      unawaited(first.close());
      time.flushMicrotasks();
      store.failWrite = false;
      final second = create()..connect();
      time.flushMicrotasks();
      expect(effects, 1);
      expect(store.cursor, 'cursor/1');
      unawaited(second.close());
      time.flushMicrotasks();
      history.events = [event('2')];
      final third = create()..connect();
      time.flushMicrotasks();
      expect(history.calls, [null, null, 'cursor/1']);
      expect(effects, 2);
      unawaited(third.close());
      time.flushMicrotasks();
    });
  });

  test(
    'selected recovery dependency reconnects and reconciles after resume',
    () {
      fakeAsync((time) {
        final channels = <FakeChannel>[];
        final connection = LiveConnection(
          endpoint: Uri.parse('ws://localhost'),
          connector: (uri, {required headers, protocols}) {
            final channel = FakeChannel();
            channels.add(channel);
            return channel;
          },
        );
        final store = Store();
        final history = History()..events = [event('1')];
        final accepted = <String>[];
        final client = RealtimeClient(
          connection: connection,
          scope: 'session',
          checkpoints: store,
          reconciler: history,
          decode: (frame) => event(frame as String),
          accept: (message) async {
            accepted.add(message.id);
          },
        );
        client.connect();
        time.flushMicrotasks();
        channels.single.incoming.add('1');
        channels.single.incoming.add('2');
        time.flushMicrotasks();
        history.events = [event('2'), event('3')];
        client.resume();
        client.resume();
        time.flushMicrotasks();
        expect(channels, hasLength(2));
        expect(channels.first.sink.closed, isTrue);
        expect(history.calls, [null, 'cursor/1']);
        expect(accepted, ['1', '2', '3']);
        expect(store.cursor, 'cursor/3');
        unawaited(client.close());
        time.flushMicrotasks();
        expect(time.nonPeriodicTimerCount + time.periodicTimerCount, 0);
      });
    },
  );

  test(
    'invalid scope and limits are rejected without registering listeners',
    () {
      final socket = FakeConnection();
      for (final scope in ['', 'valid']) {
        expect(
          () => RealtimeClient(
            connection: socket,
            scope: scope,
            checkpoints: Store(),
            reconciler: History(),
            decode: (_) => null,
            accept: (_) async {},
            maxPendingFrames: scope.isEmpty ? 1 : 0,
          ),
          throwsArgumentError,
        );
        expect(socket.frames.hasListener, isFalse);
      }
    },
  );

  test(
    'initial, reconnect and resume reconcile; duplicate signals coalesce',
    () {
      fakeAsync((time) {
        final harness = Harness();
        harness.client.connect();
        time.flushMicrotasks();
        expect(harness.history.calls, [null]);
        harness.socket.emit(RealtimeState.connected);
        time.flushMicrotasks();
        expect(harness.history.calls, hasLength(1));
        harness.client.reconnect();
        harness.socket.open();
        time.flushMicrotasks();
        harness.client.resume();
        harness.client.resume();
        harness.socket.open();
        time.flushMicrotasks();
        expect(harness.history.calls, hasLength(3));
        expect(harness.socket.resumes, 2);
        harness.close(time);
      });
    },
  );

  test('history precedes buffered live frames and overlap applies once', () {
    fakeAsync((time) {
      final gate = Completer<List<RealtimeMessage>>();
      final harness = Harness();
      harness.history.fetch = (_) => gate.future;
      harness.client.connect();
      time.flushMicrotasks();
      harness.socket.frames.add('2');
      harness.socket.frames.add('3');
      time.flushMicrotasks();
      expect(harness.accepted, isEmpty);
      gate.complete([event('1'), event('2')]);
      time.flushMicrotasks();
      expect(harness.accepted, ['1', '2', '3']);
      expect(harness.store.writes, ['cursor/1', 'cursor/2']);
      harness.close(time);
    });
  });

  test('acceptance gates checkpoint and rejection blocks later frames', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      final harness = Harness(accept: (_) => gate.future);
      harness.history.events = [event('1'), event('2')];
      harness.client.connect();
      time.flushMicrotasks();
      expect(harness.store.writes, isEmpty);
      harness.socket.frames.add('3');
      gate.completeError(StateError('secret payload'));
      time.flushMicrotasks();
      expect(harness.store.writes, isEmpty);
      expect(harness.errors, [RealtimeClientFailure.recovery]);
      harness.close(time);
    });
  });

  test('failed checkpoint retries without reapplying an accepted ID', () {
    fakeAsync((time) {
      final harness = Harness();
      harness.history.events = [event('1')];
      harness.store.failWrite = true;
      harness.client.connect();
      time.flushMicrotasks();
      expect(harness.accepted, ['1']);
      expect(harness.store.cursor, isNull);
      harness.store.failWrite = false;
      harness.client.reconnect();
      harness.socket.open();
      time.flushMicrotasks();
      expect(harness.history.calls, [null, null]);
      expect(harness.accepted, ['1']);
      expect(harness.store.cursor, 'cursor/1');
      harness.close(time);
    });
  });

  test('offline invalidates history and online reads durable checkpoint', () {
    fakeAsync((time) {
      final gate = Completer<List<RealtimeMessage>>();
      final harness = Harness();
      harness.history.fetch = (_) => gate.future;
      harness.client.connect();
      time.flushMicrotasks();
      harness.client.offline();
      gate.complete([event('stale')]);
      time.flushMicrotasks();
      expect(harness.accepted, isEmpty);
      harness.history.fetch = null;
      harness.history.events = [event('fresh')];
      harness.client.online();
      harness.socket.open();
      time.flushMicrotasks();
      expect(harness.accepted, ['fresh']);
      expect(harness.history.scopes, everyElement('session/tenant'));
      harness.close(time);
    });
  });

  test(
    'new recovery waits for in-flight acceptance before reading checkpoint',
    () {
      fakeAsync((time) {
        final gate = Completer<void>();
        final harness = Harness(accept: (_) => gate.future);
        harness.history.events = [event('1')];
        harness.client.connect();
        time.flushMicrotasks();
        harness.client.resume();
        harness.socket.open();
        time.flushMicrotasks();
        expect(harness.history.calls, hasLength(1));
        gate.complete();
        time.flushMicrotasks();
        expect(harness.history.calls, [null, null]);
        expect(harness.store.writes, ['cursor/1']);
        harness.close(time);
      });
    },
  );

  test('close fences delayed delivery and is terminal and idempotent', () {
    fakeAsync((time) {
      final gate = Completer<void>();
      final harness = Harness(accept: (_) => gate.future);
      harness.history.events = [event('1'), event('2')];
      harness.client.connect();
      time.flushMicrotasks();
      final first = harness.client.close();
      expect(identical(first, harness.client.close()), isTrue);
      time.flushMicrotasks();
      gate.complete();
      time.flushMicrotasks();
      expect(harness.store.writes, isEmpty);
      expect(harness.socket.closes, 1);
      expect(harness.socket.frames.hasListener, isFalse);
      expect(harness.socket.changes.hasListener, isFalse);
    });
  });

  test('bounded backlog fails closed and recovers at next connection', () {
    fakeAsync((time) {
      final gate = Completer<List<RealtimeMessage>>();
      final harness = Harness(maxPendingFrames: 1);
      harness.history.fetch = (_) => gate.future;
      harness.client.connect();
      time.flushMicrotasks();
      harness.socket.frames.add('1');
      harness.socket.frames.add('2');
      time.flushMicrotasks();
      gate.complete([event('1')]);
      time.flushMicrotasks();
      expect(harness.errors, [RealtimeClientFailure.overflow]);
      expect(harness.accepted, isEmpty);
      harness.history.fetch = null;
      harness.history.events = [event('1'), event('2')];
      harness.client.reconnect();
      harness.socket.open();
      time.flushMicrotasks();
      expect(harness.accepted, ['1', '2']);
      harness.close(time);
    });
  });

  test(
    'control frames ignored, malformed frames fail without leaking errors',
    () {
      fakeAsync((time) {
        final harness = Harness();
        harness.client.connect();
        time.flushMicrotasks();
        harness.socket.frames.add('control');
        harness.socket.frames.add('bad');
        harness.socket.frames.add('later');
        time.flushMicrotasks();
        expect(harness.accepted, isEmpty);
        expect(harness.errors, [RealtimeClientFailure.delivery]);
        harness.close(time);
      });
    },
  );

  test(
    'history cursor cycles and empty IDs are rejected before checkpoint',
    () {
      for (final events in [
        [event('1'), event('1')],
        [event('')],
      ]) {
        fakeAsync((time) {
          final harness = Harness();
          harness.history.events = events;
          harness.client.connect();
          time.flushMicrotasks();
          expect(harness.errors, [RealtimeClientFailure.recovery]);
          expect(
            harness.store.writes,
            events.first.id.isEmpty ? [] : ['cursor/1'],
          );
          harness.close(time);
        });
      }
    },
  );

  test('bounded ID cache and history-only checkpoints are explicit', () {
    fakeAsync((time) {
      final harness = Harness(deduplicationCapacity: 1);
      harness.client.connect();
      time.flushMicrotasks();
      for (final id in ['1', '1', '2', '1']) {
        harness.socket.frames.add(id);
      }
      time.flushMicrotasks();
      expect(harness.accepted, ['1', '2', '1']);
      expect(harness.store.writes, isEmpty);
      harness.close(time);
    });
  });
}

class Harness {
  Harness({
    RealtimeMessage? Function(Object)? decode,
    Future<void> Function(RealtimeMessage)? accept,
    int maxPendingFrames = 256,
    int deduplicationCapacity = 1024,
    Future<void> Function(String, Map<String, Object?>)? onSubscribe,
    Future<void> Function(String)? onUnsubscribe,
  }) {
    client = RealtimeClient(
      connection: socket,
      onSubscribe: onSubscribe,
      onUnsubscribe: onUnsubscribe,
      scope: 'session/tenant',
      checkpoints: store,
      reconciler: history,
      decode:
          decode ??
          (frame) {
            if (frame == 'control') return null;
            if (frame == 'bad') throw StateError('secret token and payload');
            return event(frame as String);
          },
      accept:
          accept ??
          (message) async {
            accepted.add(message.id);
          },
      maxPendingFrames: maxPendingFrames,
      deduplicationCapacity: deduplicationCapacity,
    );
    client.errors.listen(errors.add);
  }
  final socket = FakeConnection();
  final store = Store();
  final history = History();
  final accepted = <String>[];
  final errors = <RealtimeClientFailure>[];
  late final RealtimeClient client;
  void close(FakeAsync time) {
    unawaited(client.close());
    time.flushMicrotasks();
  }
}

class Store implements RealtimeCheckpointStore {
  String? cursor;
  bool failWrite = false;
  final writes = <String>[];
  @override
  Future<String?> read(String scope) async => cursor;
  @override
  Future<void> write(String scope, String value) async {
    if (failWrite) throw StateError('private storage error');
    writes.add(value);
    cursor = value;
  }
}

class History implements RealtimeReconciler {
  final calls = <String?>[];
  final scopes = <String>[];
  List<RealtimeMessage> events = [];
  Future<List<RealtimeMessage>> Function(String?)? fetch;
  @override
  Future<List<RealtimeMessage>> fetchAfter({
    required String scope,
    required String? cursor,
  }) async {
    calls.add(cursor);
    scopes.add(scope);
    return fetch == null ? events : await fetch!(cursor);
  }
}

class FakeConnection implements RealtimeConnection {
  FakeConnection({bool sync = true})
    : changes = StreamController<RealtimeState>.broadcast(sync: sync);
  final StreamController<RealtimeState> changes;
  final frames = StreamController<Object>.broadcast(sync: true);
  final failures = StreamController<RealtimeFailure>.broadcast(sync: true);
  int resumes = 0, closes = 0;
  @override
  RealtimeState state = RealtimeState.disconnected;
  @override
  Stream<RealtimeState> get states => changes.stream;
  @override
  Stream<Object> get messages => frames.stream;
  @override
  Stream<RealtimeFailure> get errors => failures.stream;
  void emit(RealtimeState value) {
    state = value;
    changes.add(value);
  }

  void open() => emit(RealtimeState.connected);
  @override
  void connect() => open();
  @override
  void reconnect() => emit(RealtimeState.reconnecting);
  @override
  void offline() => emit(RealtimeState.paused);
  @override
  void online() => reconnect();
  @override
  void resume() {
    resumes++;
    reconnect();
  }

  @override
  void send(Object frame) {}
  @override
  Future<void> close() async {
    closes++;
    emit(RealtimeState.closed);
    await Future.wait([changes.close(), frames.close(), failures.close()]);
  }
}
