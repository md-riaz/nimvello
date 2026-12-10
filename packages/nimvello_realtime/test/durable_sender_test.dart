import 'dart:async';

import 'package:nimvello_realtime/nimvello_realtime.dart';
import 'package:test/test.dart';

void main() {
  test('persists immutable payload before send and drains FIFO', () async {
    final connection = FakeConnection()..open();
    final store = MemoryStore();
    var nextId = 0;
    store.onAdd = (_) {
      if (store.rows.isEmpty) expect(connection.sent, isEmpty);
    };
    final sender = buildSender(connection, store, () => 'id-${++nextId}');
    await sender.start('account-a');

    final bytes = <int>[1, 2];
    await sender.enqueue(bytes);
    bytes[0] = 9;
    await sender.enqueue('second');

    expect(connection.sent, ['account-a|id-1|[1, 2]']);
    expect(store.rows.map((row) => row.payload), [
      <int>[1, 2],
      'second',
    ]);
    connection.ack('account-a', 'id-1');
    await flush();
    expect(connection.sent, ['account-a|id-1|[1, 2]', 'account-a|id-2|second']);
    await sender.close();
    await connection.close();
  });

  test('restart and reconnect resend the same id until matching ack', () async {
    final connection = FakeConnection()..open();
    final store = MemoryStore();
    final first = buildSender(connection, store, () => 'stable-id');
    await first.start('account-a');
    await first.enqueue('payload');
    await first.close();

    final restarted = buildSender(connection, store, () => 'unused');
    await restarted.start('account-a');
    connection.reopen();
    await flush();
    expect(connection.sent, [
      'account-a|stable-id|payload',
      'account-a|stable-id|payload',
      'account-a|stable-id|payload',
    ]);

    connection.ack('account-a', 'other-id');
    await flush();
    expect(store.rows, hasLength(1));
    connection.ack('account-a', 'stable-id');
    await flush();
    expect(store.rows, isEmpty);
    connection.ack('account-a', 'stable-id');
    await flush();
    expect(store.rows, isEmpty);
    await restarted.close();
    await connection.close();
  });

  test('retry resends an unacknowledged row on the same socket', () async {
    final connection = FakeConnection()..open();
    final store = MemoryStore();
    var nextId = 0;
    final sender = buildSender(connection, store, () => 'id-${++nextId}');
    await sender.start('account-a');
    await sender.enqueue('first');
    await sender.enqueue('second');

    await sender.retry();
    expect(connection.sent, ['account-a|id-1|first', 'account-a|id-1|first']);
    expect(store.rows.map((row) => row.id), ['id-1', 'id-2']);
    connection.ack('account-a', 'id-1');
    await flush();
    expect(connection.sent.last, 'account-a|id-2|second');
    await sender.close();
    await connection.close();
  });

  test('storage failures never lose or prematurely send a mutation', () async {
    final connection = FakeConnection()..open();
    final store = MemoryStore()..failAdd = true;
    final failures = <DurableRealtimeSenderFailure>[];
    final sender = buildSender(connection, store, () => 'id');
    sender.errors.listen(failures.add);
    await sender.start('account-a');

    await expectLater(sender.enqueue('payload'), throwsStateError);
    expect(connection.sent, isEmpty);
    store.failAdd = false;
    await sender.enqueue('payload');
    store.failRemove = true;
    connection.ack('account-a', 'id');
    await flush();
    expect(store.rows, hasLength(1));
    store.failRemove = false;
    await sender.retry();
    expect(store.rows, isEmpty);
    expect(connection.sent, ['account-a|id|payload']);
    expect(failures, [
      DurableRealtimeSenderFailure.store,
      DurableRealtimeSenderFailure.store,
    ]);
    await sender.close();
    await connection.close();
  });

  test('concurrent close waits for the same teardown', () async {
    final connection = FakeConnection()..open();
    final sender = buildSender(connection, MemoryStore(), () => 'id');
    final subscription = sender.errors.listen((_) {})..pause();
    try {
      await sender.start('account-a');

      final closing = sender.close();
      expect(sender.close(), same(closing));
      await expectLater(sender.start('account-b'), throwsStateError);
      await expectLater(sender.enqueue('after close'), throwsStateError);
      expect(sender.close(), same(closing));
      await closing.timeout(const Duration(seconds: 1));
    } finally {
      await subscription.cancel();
      await connection.close();
    }
  });

  test('stop fences late ack before account switch', () async {
    final connection = FakeConnection()..open();
    final store = MemoryStore();
    final ids = ['old-id', 'new-id'].iterator;
    final sender = buildSender(connection, store, () {
      ids.moveNext();
      return ids.current;
    });
    await sender.start('account-a');
    await sender.enqueue('old');
    await sender.stop();
    await sender.start('account-b');
    await sender.enqueue('new');

    connection.ack('account-a', 'old-id');
    await flush();
    expect(store.rows.map((row) => row.id), ['old-id', 'new-id']);
    connection.ack('account-b', 'new-id');
    await flush();
    expect(store.rows.map((row) => row.id), ['old-id']);
    await sender.stop();
    await sender.start('account-a');
    expect(connection.sent.last, 'account-a|old-id|old');
    await sender.close();
    await connection.close();
  });
}

DurableRealtimeSender buildSender(
  FakeConnection connection,
  MemoryStore store,
  String Function() createId,
) {
  return DurableRealtimeSender(
    connection: connection,
    store: store,
    createId: createId,
    encode: (mutation) =>
        '${mutation.scope}|${mutation.id}|${mutation.payload}',
    decodeAck: (frame) => frame is AckFrame
        ? RealtimeCommitAck(scope: frame.scope, id: frame.id)
        : null,
  );
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

final class AckFrame {
  const AckFrame(this.scope, this.id);
  final String scope;
  final String id;
}

final class MemoryStore implements DurableRealtimeStore {
  final rows = <DurableRealtimeMutation>[];
  bool failAdd = false;
  bool failRemove = false;
  void Function(DurableRealtimeMutation)? onAdd;

  @override
  Future<void> add(DurableRealtimeMutation mutation) async {
    onAdd?.call(mutation);
    if (failAdd) throw StateError('storage unavailable');
    rows.add(mutation);
  }

  @override
  Future<DurableRealtimeMutation?> readOldest(String scope) async {
    return rows.where((row) => row.scope == scope).firstOrNull;
  }

  @override
  Future<void> remove({required String scope, required String id}) async {
    if (failRemove) throw StateError('storage unavailable');
    rows.removeWhere((row) => row.scope == scope && row.id == id);
  }
}

final class FakeConnection implements RealtimeConnection {
  final changes = StreamController<RealtimeState>.broadcast(sync: true);
  final frames = StreamController<Object>.broadcast(sync: true);
  final failures = StreamController<RealtimeFailure>.broadcast();
  final sent = <Object>[];

  @override
  RealtimeState state = RealtimeState.disconnected;
  @override
  Stream<RealtimeState> get states => changes.stream;
  @override
  Stream<Object> get messages => frames.stream;
  @override
  Stream<RealtimeFailure> get errors => failures.stream;

  void open() {
    state = RealtimeState.connected;
    changes.add(state);
  }

  void reopen() {
    state = RealtimeState.reconnecting;
    changes.add(state);
    open();
  }

  void ack(String scope, String id) => frames.add(AckFrame(scope, id));

  @override
  void send(Object frame) => sent.add(frame);
  @override
  void connect() => open();
  @override
  void reconnect() => reopen();
  @override
  void offline() {
    state = RealtimeState.paused;
    changes.add(state);
  }

  @override
  void online() => reopen();
  @override
  void resume() => reopen();
  @override
  Future<void> close() async {
    state = RealtimeState.closed;
    await changes.close();
    await frames.close();
    await failures.close();
  }
}
