import 'dart:async';

import 'package:test/test.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

void main() {
  test('reports a failed poll and keeps polling', () async {
    final errors = <Object>[];
    var fetches = 0;
    final poller = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
      fetch: (_) async {
        fetches++;
        throw const FormatException('bad page');
      },
      accept: (_) async {},
      readCursor: () async => null,
      writeCursor: (_) async {},
      onError: (error, stackTrace) => errors.add(error),
    );
    await poller.poll();
    await poller.poll();
    poller.close();
    expect(fetches, 2);
    expect(errors, [isA<FormatException>(), isA<FormatException>()]);
  });

  test(
    'drains pages and checkpoints only after every event is accepted',
    () async {
      String? cursor;
      final accepted = <int>[];
      final calls = <String?>[];
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (value) async {
          calls.add(value);
          return value == null
              ? const RealtimePage(
                  events: [1, 2],
                  nextCursor: 'opaque/2',
                  hasMore: true,
                )
              : const RealtimePage(events: [3], nextCursor: 'opaque/3');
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
    'checkpoints an empty advancing page and continues on the next poll',
    () async {
      String? cursor;
      var fetches = 0;
      final accepted = <int>[];
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (value) async {
          fetches++;
          return value == null
              ? const RealtimePage(
                  events: [],
                  nextCursor: 'filtered/1',
                  hasMore: true,
                )
              : const RealtimePage(events: [1], nextCursor: 'event/1');
        },
        accept: (event) async => accepted.add(event),
        readCursor: () async => cursor,
        writeCursor: (value) async => cursor = value,
      );
      await poller.poll();
      expect(fetches, 1);
      expect(cursor, 'filtered/1');
      expect(accepted, isEmpty);
      await poller.poll();
      poller.close();
      expect(fetches, 2);
      expect(cursor, 'event/1');
      expect(accepted, [1]);
    },
  );

  test('empty unchanged continuation retries', () async {
    var fetches = 0, checkpoints = 0, accepts = 0;
    final unchanged = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
      fetch: (_) async {
        fetches++;
        return const RealtimePage(events: [], nextCursor: null, hasMore: true);
      },
      accept: (_) async => accepts++,
      readCursor: () async => null,
      writeCursor: (_) async => checkpoints++,
    );
    await unchanged.poll();
    expect(fetches, 1);
    expect(checkpoints, 0);
    expect(accepts, 0);
    await unchanged.poll();
    expect(fetches, 2);
    expect(unchanged.retryDelay, greaterThan(unchanged.interval));
    unchanged.close();
  });

  test('terminal empty unchanged pages stay valid', () async {
    var fetches = 0, checkpoints = 0, accepts = 0;
    final poller = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
      fetch: (_) async {
        fetches++;
        return const RealtimePage(events: [], nextCursor: 'same');
      },
      accept: (_) async => accepts++,
      readCursor: () async => 'same',
      writeCursor: (_) async => checkpoints++,
    );
    await poller.poll();
    await poller.poll();
    poller.close();
    expect(fetches, 2);
    expect(accepts, 0);
    expect(checkpoints, 0);
    expect(poller.retryDelay, poller.interval);
  });

  test(
    'rejects terminal events with an unchanged cursor on every poll',
    () async {
      var fetches = 0, checkpoints = 0, accepts = 0;
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (_) async {
          fetches++;
          return const RealtimePage(events: [1], nextCursor: 'same');
        },
        accept: (_) async => accepts++,
        readCursor: () async => 'same',
        writeCursor: (_) async => checkpoints++,
      );
      await poller.poll();
      await poller.poll();
      poller.close();
      expect(fetches, 2);
      expect(accepts, 0);
      expect(checkpoints, 0);
      expect(poller.retryDelay, greaterThan(poller.interval));
    },
  );

  test(
    'failure retries with bounded backoff and offline/close stop scheduling',
    () async {
      var attempts = 0;
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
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
    final gate = Completer<RealtimePage<int>>();
    var fetches = 0, accepted = 0;
    final poller = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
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
    gate.complete(const RealtimePage(events: [1], nextCursor: '1'));
    await first;
    expect(accepted, 0);
  });

  test(
    'rejects stalled and cyclic cursor pages before accepting events',
    () async {
      String? cursor;
      var accepts = 0, fetches = 0;
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (value) async {
          fetches++;
          return RealtimePage(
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
    final errors = <Object>[];
    final poller = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
      fetch: (_) async =>
          const RealtimePage(events: [1], nextCursor: null, hasMore: true),
      accept: (_) async => accepts++,
      readCursor: () async => null,
      writeCursor: (_) async => checkpoints++,
      onError: (error, _) => errors.add(error),
    );
    await poller.poll();
    poller.close();
    expect(errors.single, isA<RealtimeException>());
    expect(accepts, 0);
    expect(checkpoints, 0);
  });

  test('a failed checkpoint can replay the same uncommitted page', () async {
    var accepts = 0, writes = 0;
    String? cursor;
    final poller = RealtimePoller<int>(
      transport: RealtimeTransport.polling,
      fetch: (_) async => const RealtimePage(events: [1], nextCursor: 'a'),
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
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (_) async {
          fetches++;
          return RealtimePage(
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

  test(
    'resume while busy schedules a poll after the in-flight poll settles',
    () async {
      final first = Completer<RealtimePage<int>>();
      final second = Completer<RealtimePage<int>>();
      var fetches = 0;
      final poller = RealtimePoller<int>(
        transport: RealtimeTransport.polling,
        fetch: (_) => fetches++ == 0 ? first.future : second.future,
        accept: (_) async {},
        readCursor: () async => null,
        writeCursor: (_) async {},
      );
      final polling = poller.poll();
      await Future<void>.delayed(Duration.zero);
      poller.offline();
      poller.resume();
      first.complete(const RealtimePage(events: [], nextCursor: null));
      await polling;
      await Future<void>.delayed(Duration.zero);
      expect(fetches, 2);
      poller.close();
      second.complete(const RealtimePage(events: [], nextCursor: null));
    },
  );
}
