import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:nimvello_storage/testing.dart';

class _Storage extends FakeStorage {
  bool fail = false;

  @override
  Future<void> setJson(String key, Object? value) async {
    if (fail) throw Exception('disk full');
    await super.setJson(key, value);
  }
}

/// Answers every request with [answer]: a status code, a JSON body, or `null`
/// for a server that can't be reached.
class _Adapter implements HttpClientAdapter {
  final sent = <RequestOptions>[];
  FutureOr<Object?> Function(RequestOptions options) answer = (_) =>
      <String, Object?>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    final value = await answer(options);
    if (value == null) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return ResponseBody.fromString(
      jsonEncode(value is int ? {'message': 'No.'} : value),
      value is int ? value : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

OfflineRequest _request(String path, {Object? data}) => OfflineRequest(
  id: path,
  method: 'POST',
  path: path,
  data: data,
  createdAt: DateTime(2026),
);

void main() {
  late _Storage storage;
  late _Adapter server;
  late ApiHttpClient api;
  late OfflineRequestQueue queue;
  final rejected = <(String, String)>[];

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    rejected.clear();
    storage = _Storage();
    server = _Adapter();
    api = ApiHttpClient(baseUrl: 'https://example.test');
    api.dio.httpClientAdapter = server;
    queue = OfflineRequestQueue(
      storage: storage,
      api: api,
      onRejected: (request, error) =>
          rejected.add((request.path, error.message)),
    );
    api.addInterceptor(OfflineQueueInterceptor(queue));
    await queue.load();
  });

  tearDown(() => queue.dispose());

  Future<void> write(String path, {Object? data}) async {
    await expectLater(
      api.post<Object?>(path, data: data ?? {'title': path}),
      throwsA(isA<ApiException>()),
    );
    await pumpEventQueue();
  }

  test('a body that is not JSON is not queued', () async {
    await expectLater(
      queue.enqueue(_request('/bad', data: {'at': DateTime(2026)})),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
    expect(queue.pending, isEmpty);
    await queue.enqueue(_request('/good'));
    await queue.flush();
    expect(server.sent.single.path, '/good');
  });

  test('a write that could not be saved is not queued', () async {
    storage.fail = true;
    await expectLater(queue.enqueue(_request('/notes')), throwsException);
    expect(queue.pending, isEmpty);
    await queue.flush();
    expect(server.sent, isEmpty);
  });

  test('a write made during a flush is queued', () async {
    final slow = Completer<void>();
    server.answer = (options) async {
      if (options.path != '/slow') return null;
      await slow.future;
      return <String, Object?>{};
    };
    await queue.enqueue(_request('/slow'));
    final flush = queue.flush();
    await pumpEventQueue();
    expect(queue.isFlushing, isTrue);

    await write('/mine');
    expect([for (final r in queue.pending) r.path], ['/slow', '/mine']);

    slow.complete();
    await flush;
    expect([for (final r in queue.pending) r.path], ['/mine']);
  });

  test('a request outside the user scope is not queued', () async {
    server.answer = (_) => null;
    for (final path in ['/auth/register', '/auth/password/reset']) {
      await expectLater(
        api.post<Object?>(
          path,
          data: {'password': 'secret'},
          userScoped: false,
        ),
        throwsA(isA<ApiException>()),
      );
    }
    await pumpEventQueue();
    expect(queue.pending, isEmpty);
    expect(storage.getJson('velora.offline.queue'), isNull);
    expect(server.sent.first.headers, isNot(contains('Idempotency-Key')));
  });

  test('a path can opt in to be queued outside the user scope', () async {
    api.dio.interceptors.removeWhere((i) => i is OfflineQueueInterceptor);
    api.addInterceptor(
      OfflineQueueInterceptor(queue, unscopedPathsToQueue: {'/feedback'}),
    );
    server.answer = (_) => null;
    await expectLater(
      api.post<Object?>('/feedback', data: {'x': 1}, userScoped: false),
      throwsA(isA<ApiException>()),
    );
    await pumpEventQueue();
    expect(queue.pending.single.path, '/feedback');
  });

  test('every attempt of a write has the same Idempotency-Key', () async {
    server.answer = (_) => null;
    await write('/notes');
    await queue.flush();
    final keys = [for (final o in server.sent) o.headers['Idempotency-Key']];
    expect(keys, hasLength(2));
    expect(keys.first, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(keys.last, keys.first);
    expect(queue.pending, hasLength(1), reason: 'the replay is not queued');

    final reloaded = await OfflineRequestQueue(
      storage: storage,
      api: api,
    ).load();
    expect(reloaded.pending.single.idempotencyKey, keys.first);

    server.answer = (_) => <String, Object?>{};
    await queue.enqueue(_request('/other'));
    await queue.flush();
    final other = server.sent.last.headers['Idempotency-Key'];
    expect(other, isNot(keys.first));
    expect(other, isNotNull);
  });

  test('a stored queue that is no JSON object loads as empty', () async {
    await storage.set('velora.offline.queue', '{broken');

    await queue.load();

    expect(queue.pending, isEmpty);
  });

  test('a write saved by an earlier version gets a key that stays', () async {
    await storage.setJson('velora.offline.queue', {
      'items': [_request('/notes').toJson()..remove('idempotencyKey')],
    });
    await queue.load();
    final key = queue.pending.single.idempotencyKey;
    expect(key, isNotNull);
    await queue.load();
    expect(queue.pending.single.idempotencyKey, key);
  });

  test('a 2xx that says success: false is reported', () async {
    server.answer = (options) => {
      'success': options.path != '/bad',
      'message': 'Taken.',
    };
    await queue.enqueue(_request('/bad'));
    await queue.enqueue(_request('/good'));
    await queue.flush();
    expect(rejected, [('/bad', 'Taken.')]);
    expect(queue.pending, isEmpty);
  });

  group('retries while online', () {
    var online = true;

    /// A queue with one write, which the server answers with [status].
    Future<void> send(int? status) async {
      online = true;
      queue = OfflineRequestQueue(
        storage: storage,
        api: api,
        isOnline: () => online,
        retryDelay: const Duration(milliseconds: 20),
        maxRetryDelay: const Duration(milliseconds: 40),
      );
      server.answer = (_) => status ?? <String, Object?>{};
      await queue.enqueue(_request('/notes'));
      await queue.flush();
    }

    Future<void> wait() =>
        Future<void>.delayed(const Duration(milliseconds: 150));

    test('after a server error, with a growing delay, until sent', () async {
      await send(503);
      await wait();
      // 20, 40, 40 ms: not every 20 ms.
      expect(server.sent.length, inInclusiveRange(3, 5));
      server.answer = (_) => <String, Object?>{};
      await wait();
      expect(queue.pending, isEmpty);
    });

    test('after a timeout', () async {
      online = true;
      await send(408);
      server.answer = (options) => throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
      await wait();
      expect(server.sent.length, greaterThan(2));
    });

    for (final (name, stop) in <(String, Future<void> Function())>[
      ('logout', () => queue.clear()),
      ('dispose', () async => queue.dispose()),
      ('going offline', () async => online = false),
    ]) {
      test('but not after $name', () async {
        await send(500);
        await stop();
        final sent = server.sent.length;
        await wait();
        expect(server.sent, hasLength(sent));
      });
    }

    test('but not after a refusal of the token', () async {
      await send(401);
      await wait();
      expect(server.sent, hasLength(1));
    });
  });

  test('flush does not throw when saving or onRejected fails', () async {
    queue = OfflineRequestQueue(
      storage: storage,
      api: api,
      onRejected: (_, _) => throw StateError('boom'),
    );
    server.answer = (options) => options.path == '/bad' ? 422 : {};
    await queue.enqueue(_request('/bad'));
    await queue.enqueue(_request('/good'));
    storage.fail = true;
    await queue.flush();
    expect(server.sent, hasLength(2));
    expect(queue.pending, isEmpty);
  });
}
