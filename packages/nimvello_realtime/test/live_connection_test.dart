import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:nimvello_realtime/src/live_connection.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test(
    'reconnect stays lazy until explicit connect, then replaces the socket',
    () {
      fakeAsync((clock) {
        var credentials = 0;
        final channels = <FakeChannel>[];
        final connection = LiveConnection(
          endpoint: endpoint,
          tokenProvider: () {
            credentials++;
            return null;
          },
          connector: (uri, {required headers, protocols}) {
            final channel = FakeChannel();
            channels.add(channel);
            return channel;
          },
        );
        connection.reconnect();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.disconnected);
        expect(credentials, 0);
        expect(channels, isEmpty);
        expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);

        connection.offline();
        connection.reconnect();
        connection.online();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.disconnected);
        expect(credentials, 0);
        expect(channels, isEmpty);

        connection.connect();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.connected);
        expect(credentials, 1);
        connection.reconnect();
        clock.flushMicrotasks();
        expect(credentials, 2);
        expect(channels, hasLength(2));
        expect(channels.first.sink.closed, isTrue);
        connection.close();
        clock.flushMicrotasks();
        expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
      });
    },
  );

  test('a connection validates endpoint without leaking it', () {
    expect(
      () => const WebSocketRealtime().connection(
        endpoint: Uri.parse('https://secret.test'),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.toString(),
          'redacted',
          isNot(contains('secret')),
        ),
      ),
    );
    expect(
      () => const WebSocketRealtime().connection(
        endpoint: Uri.parse('ws://localhost'),
        maxAttempts: 0,
      ),
      throwsArgumentError,
    );
  });

  test('maps frames and states, sends only when open, close is terminal', () {
    fakeAsync((clock) {
      final channel = FakeChannel();
      final connection = LiveConnection(
        endpoint: endpoint,
        connector: (uri, {required headers, protocols}) => channel,
      );
      final states = <RealtimeState>[];
      final messages = <Object>[];
      final errors = <RealtimeFailure>[];
      var done = 0;
      connection.states.listen(states.add, onDone: () => done++);
      connection.messages.listen(messages.add, onDone: () => done++);
      connection.errors.listen(errors.add, onDone: () => done++);
      expect(
        () => connection.send('early'),
        _sendFailure(RealtimeFailure.connection),
      );
      connection.connect();
      connection.connect();
      clock.flushMicrotasks();
      expect(connection.state, RealtimeState.connected);
      channel.incoming.add('hello');
      channel.incoming.add([1, 2]);
      channel.incoming.add({'secret': 'invalid frame'});
      clock.flushMicrotasks();
      expect(messages, [
        'hello',
        [1, 2],
      ]);
      expect(errors, [RealtimeFailure.protocol]);
      connection.send('outgoing');
      expect(channel.sink.sent, ['outgoing']);
      expect(
        () => connection.send([256]),
        _sendFailure(RealtimeFailure.protocol),
      );
      channel.sink.failSend = true;
      expect(
        () => connection.send('payload'),
        _sendFailure(RealtimeFailure.connection),
      );
      final closing = connection.close();
      expect(identical(closing, connection.close()), isTrue);
      connection.connect();
      connection.resume();
      connection.online();
      clock.flushMicrotasks();
      expect(states, [
        RealtimeState.connecting,
        RealtimeState.connected,
        RealtimeState.closed,
      ]);
      expect(done, 3);
      expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
    });
  });

  test('dependency retry refreshes credentials; resume coalesces and replaces socket', () {
    fakeAsync((clock) {
      final channels = <FakeChannel>[];
      final headersSeen = <Map<String, String>>[];
      var tokens = 0;
      final connection = LiveConnection(
        endpoint: endpoint,
        tokenProvider: () => 'synthetic-${++tokens}',
        connector: (uri, {required headers, protocols}) {
          headersSeen.add(headers);
          final channel = FakeChannel();
          channels.add(channel);
          return channel;
        },
      );
      connection.connect();
      clock.flushMicrotasks();
      channels.first.serverClose(4000);
      clock.flushMicrotasks();
      expect(connection.state, RealtimeState.reconnecting);
      clock.elapse(const Duration(seconds: 2));
      expect(channels, hasLength(2));
      connection.resume();
      connection.resume();
      clock.flushMicrotasks();
      expect(channels, hasLength(3));
      expect(channels[1].sink.closed, isTrue);
      expect(headersSeen.map((h) => h['Authorization']), [
        'Bearer synthetic-1',
        'Bearer synthetic-2',
        'Bearer synthetic-3',
      ]);
      connection.close();
      clock.flushMicrotasks();
      expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
    });
  });

  test(
    'offline invalidates pending credentials, suppresses retries and resume',
    () {
      fakeAsync((clock) {
        final pending = Completer<String?>();
        var tokens = 0, attempts = 0;
        final connection = LiveConnection(
          endpoint: endpoint,
          tokenProvider: () => ++tokens == 1 ? pending.future : 'fresh',
          connector: (uri, {required headers, protocols}) {
            attempts++;
            expect(headers['Authorization'], 'Bearer fresh');
            return FakeChannel();
          },
        );
        connection.connect();
        connection.offline();
        connection.offline();
        connection.resume();
        pending.complete('stale');
        clock.elapse(const Duration(minutes: 5));
        expect(attempts, 0);
        expect(connection.state, RealtimeState.paused);
        connection.online();
        connection.online();
        clock.flushMicrotasks();
        expect(attempts, 1);
        connection.offline();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.paused);
        expect(
          () => connection.send('offline'),
          _sendFailure(RealtimeFailure.connection),
        );
        connection.online();
        clock.flushMicrotasks();
        expect(attempts, 2);
        connection.close();
        clock.flushMicrotasks();
        expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
      });
    },
  );

  test('starting offline waits for online, connectivity does not imply reachability', () {
    fakeAsync((clock) {
      var attempts = 0;
      final errors = <RealtimeFailure>[];
      final connection = LiveConnection(
        endpoint: endpoint,
        maxAttempts: 2,
        connector: (uri, {required headers, protocols}) {
          attempts++;
          throw StateError('401 secret endpoint and credentials');
        },
      );
      connection.errors.listen(errors.add);
      connection.offline();
      connection.connect();
      clock.elapse(const Duration(minutes: 1));
      expect(attempts, 0);
      connection.online();
      clock.flushMicrotasks();
      expect(connection.state, RealtimeState.reconnecting);
      clock.elapse(const Duration(minutes: 1));
      expect(attempts, 2);
      expect(connection.state, RealtimeState.closed);
      expect(errors, [
        RealtimeFailure.connection,
        RealtimeFailure.connection,
        RealtimeFailure.retryLimit,
      ]);
      connection.reconnect();
      expect(attempts, 2);
      expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
    });
  });

  test('by default an outage of any length is retried, with capped delays', () {
    fakeAsync((clock) {
      var attempts = 0;
      var down = true;
      final connection = LiveConnection(
        endpoint: endpoint,
        connector: (uri, {required headers, protocols}) {
          attempts++;
          if (down) throw StateError('unreachable');
          return FakeChannel();
        },
      );
      connection.connect();
      clock.elapse(const Duration(hours: 1));
      expect(connection.state, RealtimeState.reconnecting);
      expect(attempts, greaterThan(100));
      down = false;
      clock.elapse(const Duration(seconds: 30));
      expect(connection.state, RealtimeState.connected);
      connection.close();
      clock.flushMicrotasks();
    });
  });

  test('resume forces another attempt once the previous one has failed', () {
    fakeAsync((clock) {
      var attempts = 0;
      final connection = LiveConnection(
        endpoint: endpoint,
        connector: (uri, {required headers, protocols}) {
          attempts++;
          throw StateError('unreachable');
        },
      );
      connection.connect();
      clock.flushMicrotasks();
      expect(attempts, 1);
      connection.resume();
      clock.flushMicrotasks();
      expect(attempts, 2);
      connection.resume();
      clock.flushMicrotasks();
      expect(attempts, 3);
      connection.close();
      clock.flushMicrotasks();
    });
  });

  for (final code in [4401, 4403, 1008]) {
    test('permanent close $code stops retry and discards secret reason', () {
      fakeAsync((clock) {
        final channel = FakeChannel();
        final errors = <RealtimeFailure>[];
        final connection = LiveConnection(
          endpoint: endpoint,
          connector: (uri, {required headers, protocols}) => channel,
        );
        connection.errors.listen(errors.add);
        connection.connect();
        clock.flushMicrotasks();
        channel.serverClose(code);
        clock.elapse(const Duration(minutes: 1));
        expect(
          connection.state,
          code == 1008 ? RealtimeState.closed : RealtimeState.unauthorized,
        );
        expect(errors, [
          code == 1008
              ? RealtimeFailure.connection
              : RealtimeFailure.unauthorized,
        ]);
        connection.close();
        clock.flushMicrotasks();
        expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
      });
    });
  }

  test('explicit credential rejection is terminal before any socket opens', () {
    fakeAsync((clock) {
      var attempts = 0;
      final connection = LiveConnection(
        endpoint: endpoint,
        tokenProvider: () => throw const RealtimeUnauthorized(),
        connector: (uri, {required headers, protocols}) {
          attempts++;
          return FakeChannel();
        },
      );
      connection.connect();
      clock.elapse(const Duration(minutes: 1));
      expect(attempts, 0);
      expect(connection.state, RealtimeState.unauthorized);
      expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
    });
  });

  test(
    'credential replacement and close invalidate late handshake completion',
    () {
      fakeAsync((clock) {
        final channels = <FakeChannel>[];
        final connection = LiveConnection(
          endpoint: endpoint,
          connector: (uri, {required headers, protocols}) {
            final channel = FakeChannel(readyImmediately: false);
            channels.add(channel);
            return channel;
          },
        );
        connection.connect();
        clock.flushMicrotasks();
        connection.reconnect();
        clock.flushMicrotasks();
        channels[0].handshake.complete();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.reconnecting);
        connection.close();
        channels[1].handshake.complete();
        clock.flushMicrotasks();
        expect(connection.state, RealtimeState.closed);
        expect(channels.every((c) => c.sink.closed), isTrue);
        expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
      });
    },
  );

  test('heartbeat emits pings, consumes pongs, resets on traffic, and reconnects when idle', () {
    fakeAsync((clock) {
      final channels = <FakeChannel>[];
      final messages = <Object>[];
      final errors = <RealtimeFailure>[];
      final connection = LiveConnection(
        endpoint: endpoint,
        heartbeat: RealtimeHeartbeat(
          interval: const Duration(seconds: 10),
          timeout: const Duration(seconds: 4),
        ),
        connector: (uri, {required headers, protocols}) {
          final channel = FakeChannel();
          channels.add(channel);
          return channel;
        },
      );
      connection.messages.listen(messages.add);
      connection.errors.listen(errors.add);
      connection.connect();
      clock.flushMicrotasks();
      expect(connection.state, RealtimeState.connected);

      // Ping sent at 10s; pong before 14s is consumed and keeps connection alive.
      clock.elapse(const Duration(seconds: 10));
      expect(channels[0].sink.sent, ['{"type":"ping"}']);
      channels[0].incoming.add('{"type":"pong"}');
      clock.elapse(const Duration(seconds: 5));
      expect(messages, isEmpty);
      expect(channels.length, 1);

      // Non-pong inbound frame also proves liveness and reaches messages.
      clock.elapse(const Duration(seconds: 5));
      expect(channels[0].sink.sent.length, 2);
      channels[0].incoming.add('{"type":"data"}');
      clock.elapse(const Duration(seconds: 5));
      expect(messages, ['{"type":"data"}']);
      expect(channels.length, 1);

      // Silence past timeout triggers reconnect with a fresh socket.
      clock.elapse(const Duration(seconds: 5));
      expect(channels[0].sink.sent.length, 3);
      clock.elapse(const Duration(seconds: 4));
      expect(errors, [RealtimeFailure.connection]);
      clock.elapse(const Duration(seconds: 5));
      expect(channels.length, 2);
      expect(connection.state, RealtimeState.connected);

      connection.offline();
      clock.elapse(const Duration(seconds: 30));
      expect(channels[1].sink.sent, isEmpty);
      connection.close();
      clock.flushMicrotasks();
      expect(clock.nonPeriodicTimerCount + clock.periodicTimerCount, 0);
    });
  });

  test('heartbeat rejects non-positive durations', () {
    expect(
      () => RealtimeHeartbeat(interval: Duration.zero),
      throwsArgumentError,
    );
    expect(
      () => RealtimeHeartbeat(timeout: const Duration(seconds: -1)),
      throwsArgumentError,
    );
  });
}

Matcher _sendFailure(RealtimeFailure failure) => throwsA(
  isA<RealtimeException>()
      .having((e) => e.failure, 'failure', failure)
      .having((e) => '$e', 'redacted', isNot(contains('secret'))),
);

final endpoint = Uri.parse('ws://localhost/unused');

class FakeChannel extends StreamChannelMixin<Object?>
    implements WebSocketChannel {
  FakeChannel({bool readyImmediately = true}) {
    if (readyImmediately) handshake.complete();
  }
  final incoming = StreamController<Object?>();
  final handshake = Completer<void>();
  @override
  final FakeSink sink = FakeSink();
  @override
  Stream<Object?> get stream => incoming.stream;
  @override
  Future<void> get ready => handshake.future;
  @override
  String? get protocol => null;
  @override
  int? closeCode;
  @override
  String? get closeReason => 'synthetic-secret';
  void serverClose(int code) {
    closeCode = code;
    incoming.close();
  }
}

class FakeSink implements WebSocketSink {
  final sent = <Object?>[];
  final _done = Completer<void>();
  bool closed = false, failSend = false;
  @override
  void add(Object? data) {
    if (failSend) throw StateError('secret');
    sent.add(data);
  }

  @override
  Future<void> close([int? code, String? reason]) {
    closed = true;
    if (!_done.isCompleted) _done.complete();
    return done;
  }

  @override
  Future<void> get done => _done.future;
  @override
  Future<void> addStream(Stream stream) async {
    await for (final data in stream) {
      add(data);
    }
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      throw UnimplementedError();
}
