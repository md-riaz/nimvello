import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:nimvello_storage/testing.dart';

/// Records every request. Fails each with [failure], or answers 200.
class _Adapter implements HttpClientAdapter {
  final sent = <RequestOptions>[];
  DioExceptionType? failure = DioExceptionType.connectionError;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    if (failure case final type?) {
      throw DioException(requestOptions: options, type: type);
    }
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Prefix extends ApiInterceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.path = '/v1${options.path}';
    handler.next(options);
  }
}

void main() {
  late _Adapter server;
  late ApiHttpClient api;
  late OfflineRequestQueue queue;

  Future<void> setUpQueue([
    List<ApiInterceptor> interceptors = const [],
  ]) async {
    FlutterSecureStorage.setMockInitialValues({});
    server = _Adapter();
    api = ApiHttpClient(
      baseUrl: 'https://example.test',
      interceptors: interceptors,
    );
    api.dio.httpClientAdapter = server;
    queue = OfflineRequestQueue(storage: FakeStorage(), api: api);
    api.addInterceptor(OfflineQueueInterceptor(queue));
  }

  tearDown(() => queue.dispose());

  Future<void> write({Object? data = const {'a': 1}}) async {
    await expectLater(
      api.post<Object?>('/notes', data: data),
      throwsA(isA<ApiException>()),
    );
    await pumpEventQueue();
  }

  test(
    'the queue\'s key does not make RetryInterceptor repeat a write',
    () async {
      await setUpQueue([RetryInterceptor(delay: Duration.zero)]);
      await write();
      expect(server.sent, hasLength(1));
      expect(queue.pending, hasLength(1));
      await queue.flush();
      expect(server.sent, hasLength(2), reason: 'a replay is not repeated');
    },
  );

  test('a retried write that carries its own key is queued once', () async {
    await setUpQueue([RetryInterceptor(delay: Duration.zero)]);
    await expectLater(
      api.dio.post<Object?>(
        '/notes',
        options: Options(headers: {'Idempotency-Key': 'mine'}),
      ),
      throwsA(isA<DioException>()),
    );
    await pumpEventQueue();
    expect(server.sent, hasLength(4));
    expect(queue.pending.single.idempotencyKey, 'mine');
  });

  test('a replay whose path an interceptor rewrites is not queued', () async {
    await setUpQueue([_Prefix()]);
    await write();
    await queue.flush();
    await pumpEventQueue();
    await queue.flush();
    await pumpEventQueue();
    expect(queue.pending.single.path, '/notes');
    server.failure = null;
    await queue.flush();
    expect(server.sent.last.path, '/v1/notes');
    expect(queue.pending, isEmpty);
  });

  test('a path that an interceptor rewrites stays excluded', () async {
    await setUpQueue([_Prefix()]);
    api.dio.interceptors.removeWhere((i) => i is OfflineQueueInterceptor);
    api.addInterceptor(
      OfflineQueueInterceptor(queue, excludedPaths: {'/notes'}),
    );
    await write();
    expect(queue.pending, isEmpty);
  });

  for (final header in <String?>[null, 'X-Request-Id']) {
    test('the idempotency header can be $header', () async {
      await setUpQueue();
      api.dio.interceptors.removeWhere((i) => i is OfflineQueueInterceptor);
      queue = OfflineRequestQueue(
        storage: FakeStorage(),
        api: api,
        idempotencyHeader: header,
      );
      api.addInterceptor(OfflineQueueInterceptor(queue));
      await write();
      await queue.flush();
      expect(server.sent, hasLength(2));
      for (final sent in server.sent) {
        expect(sent.headers, isNot(contains('Idempotency-Key')));
        if (header != null) {
          expect(sent.headers[header], queue.pending.single.idempotencyKey);
        }
      }
    });
  }

  test('a replay waits longer, and timeouts stop the retries', () async {
    await setUpQueue();
    queue.dispose();
    queue = OfflineRequestQueue(
      storage: FakeStorage(),
      api: api,
      retryDelay: const Duration(milliseconds: 1),
      maxRetryDelay: const Duration(milliseconds: 1),
    );
    server.failure = DioExceptionType.receiveTimeout;
    await queue.enqueue(
      OfflineRequest(
        id: '1',
        method: 'POST',
        path: '/slow',
        createdAt: DateTime(2026),
      ),
    );
    await queue.flush();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.sent.first.receiveTimeout, const Duration(minutes: 2));
    expect(server.sent, hasLength(4));
    expect(queue.pending, hasLength(1), reason: 'the write is kept');

    server.failure = null;
    await queue.flush();
    expect(queue.pending, isEmpty);
  });
}
