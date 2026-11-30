import 'dart:async';

import 'package:test/test.dart';
import 'package:velora_realtime/velora_realtime.dart';

void main() {
  test(
    'drains pages and checkpoints only after every event is accepted',
    () async {
      String? cursor;
      final accepted = <int>[];
      final calls = <String?>[];
      final poller = VeloraRealtimePoller<int>(
        transport: VeloraRealtimeTransport.polling,
        fetch: (value) async {
          calls.add(value);
          return value == null
              ? const VeloraRealtimePage(
                  events: [1, 2],
                  nextCursor: 'opaque/2',
                  hasMore: true,
                )
              : const VeloraRealtimePage(events: [3], nextCursor: 'opaque/3');
        },
        accept: (event) async => accepted.add(event),
        readCursor: () async => cursor,
        writeCursor: (value) async => cursor = value,
      );
      await poller.poll();
      poller.close();
      expect(accepted, [1, 2, 3]);
      expect(calls, [null, 'opaque/2']);
      expect(cursor, 'opaque/3');
    },
  );

  test(
    'failure retries with bounded backoff and offline/close stop scheduling',
    () async {
      var attempts = 0;
      final poller = VeloraRealtimePoller<int>(
        transport: VeloraRealtimeTransport.polling,
        interval: const Duration(seconds: 2),
        maxRetryDelay: const Duration(seconds: 5),
        fetch: (_) async {
          attempts++;
          throw StateError('offline');
        },
        accept: (_) async {},
        readCursor: () async => null,
        writeCursor: (_) async {},
      );
      await poller.poll();
      expect(poller.retryDelay, const Duration(seconds: 2));
      await poller.poll();
      expect(poller.retryDelay, const Duration(seconds: 4));
      await poller.poll();
      expect(poller.retryDelay, const Duration(seconds: 5));
      poller.offline();
      await poller.poll();
      expect(attempts, 3);
      poller.resume();
      await poller.poll();
      expect(attempts, 4);
      poller.close();
      poller.resume();
      expect(poller.isRunning, isFalse);
    },
  );

  test('never overlaps fetches and does not accept after close', () async {
    final gate = Completer<VeloraRealtimePage<int>>();
    var fetches = 0, accepted = 0;
    final poller = VeloraRealtimePoller<int>(
      transport: VeloraRealtimeTransport.polling,
      fetch: (_) {
        fetches++;
        return gate.future;
      },
      accept: (_) async => accepted++,
      readCursor: () async => null,
      writeCursor: (_) async {},
    );
    final first = poller.poll();
    await Future<void>.delayed(Duration.zero);
    await poller.poll();
    expect(fetches, 1);
    poller.close();
    gate.complete(const VeloraRealtimePage(events: [1], nextCursor: '1'));
    await first;
    expect(accepted, 0);
  });

  test(
    'rejects stalled and cyclic cursor pages before accepting events',
    () async {
      String? cursor;
      var accepts = 0, fetches = 0;
      final poller = VeloraRealtimePoller<int>(
        transport: VeloraRealtimeTransport.polling,
        fetch: (value) async {
          fetches++;
          return VeloraRealtimePage(
            events: [fetches],
            nextCursor: fetches == 1 ? 'a' : null,
            hasMore: true,
          );
        },
        accept: (_) async => accepts++,
        readCursor: () async => cursor,
        writeCursor: (value) async => cursor = value,
      );
      await poller.poll();
      expect(accepts, 1);
      expect(cursor, 'a');
      await poller.poll();
      poller.close();
      expect(fetches, 3);
      expect(accepts, 1);
      expect(cursor, 'a');
    },
  );

  test('rejects a page that does not advance the initial cursor', () async {
    var accepts = 0, checkpoints = 0;
    final poller = VeloraRealtimePoller<int>(
      transport: VeloraRealtimeTransport.polling,
      fetch: (_) async => const VeloraRealtimePage(
        events: [1],
        nextCursor: null,
        hasMore: true,
      ),
      accept: (_) async => accepts++,
      readCursor: () async => null,
      writeCursor: (_) async => checkpoints++,
    );
    await poller.poll();
    poller.close();
    expect(accepts, 0);
    expect(checkpoints, 0);
  });

  test('a failed checkpoint can replay the same uncommitted page', () async {
    var accepts = 0, writes = 0;
    String? cursor;
    final poller = VeloraRealtimePoller<int>(
      transport: VeloraRealtimeTransport.polling,
      fetch: (_) async =>
          const VeloraRealtimePage(events: [1], nextCursor: 'a'),
      accept: (_) async => accepts++,
      readCursor: () async => cursor,
      writeCursor: (value) async {
        writes++;
        if (writes == 1) throw StateError('store failed');
        cursor = value;
      },
    );
    await poller.poll();
    await poller.poll();
    poller.close();
    expect(accepts, 2);
    expect(cursor, 'a');
  });

  test(
    'close while checkpoint is in flight prevents further page work',
    () async {
      final checkpoint = Completer<void>();
      var fetches = 0, accepts = 0, checkpoints = 0;
      final poller = VeloraRealtimePoller<int>(
        transport: VeloraRealtimeTransport.polling,
        fetch: (_) async {
          fetches++;
          return VeloraRealtimePage(
            events: [fetches],
            nextCursor: '$fetches',
            hasMore: true,
          );
        },
        accept: (_) async => accepts++,
        readCursor: () async => null,
        writeCursor: (_) {
          checkpoints++;
          return checkpoint.future;
        },
      );
      final polling = poller.poll();
      await Future<void>.delayed(Duration.zero);
      expect(checkpoints, 1);
      poller.close();
      checkpoint.complete();
      await polling;
      expect(fetches, 1);
      expect(accepts, 1);
      expect(checkpoints, 1);
    },
  );
}
