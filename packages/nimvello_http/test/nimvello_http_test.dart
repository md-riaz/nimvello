import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'support/test_session.dart';

void main() {
  test(
    'standalone client reads a fresh token and unwraps its response',
    () async {
      final session = TestSession('first');
      final authorization = <Object?>[];
      final hosts = <String>[];
      final client = ApiHttpClient(
        baseUrl: 'https://example.invalid',
        session: () => session,
        responseConfig: const ResponseConfig(
          successKey: 'ok',
          dataKey: 'payload',
        ),
      );
      addTearDown(client.dio.close);
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            hosts.add(options.uri.host);
            authorization.add(options.headers['Authorization']);
            handler.resolve(
              Response<Object?>(
                requestOptions: options,
                statusCode: 200,
                data: {'ok': true, 'payload': 42},
              ),
            );
          },
        ),
      );

      final response = await client.get<int>(
        '/value',
        parser: (json) => json as int,
      );
      expect(response.success, isTrue);
      expect(response.data, 42);
      session.token = 'second';
      await client.get<int>('/value', parser: (json) => json as int);
      expect(authorization, ['Bearer first', 'Bearer second']);
      expect(hosts, ['example.invalid', 'example.invalid']);
    },
  );

  group('a rejected token', () {
    late ApiHttpClient client;
    late TestSession session;
    TestSession? current;
    var status = 401;

    setUp(() {
      current = session = TestSession('token');
      status = 401;
      client = ApiHttpClient(
        baseUrl: 'https://example.invalid/api',
        session: () => current,
      );
      client.dio.httpClientAdapter = _StatusAdapter(() => status);
      addTearDown(client.dio.close);
    });

    Future<ApiException> failure(Future<Object?> request) async {
      try {
        await request;
      } on ApiException catch (error) {
        return error;
      }
      fail('The request succeeded.');
    }

    test('is reported with the token that was sent', () async {
      final error = await failure(client.get<Object?>('/posts'));
      expect(error.statusCode, 401);
      expect(error.message, 'Unauthenticated.');
      expect(error.sessionEnded, isTrue);
      expect(session.rejected, ['token']);
    });

    test('is an ordinary error while the session goes on', () async {
      session.over = false;
      final error = await failure(client.get<Object?>('/posts'));
      expect(error.sessionEnded, isFalse);
      expect(session.rejected, ['token']);
    });

    test('is not a session matter for other requests or answers', () async {
      Future<void> ignored(Future<Object?> request) async {
        expect((await failure(request)).sessionEnded, isFalse);
        expect(session.rejected, isEmpty);
      }

      await ignored(client.post<Object?>('/login', userScoped: false));
      await ignored(client.get<Object?>('https://other.invalid/posts'));
      status = 403;
      await ignored(client.get<Object?>('/posts'));
      status = 401;
      session.token = null;
      await ignored(client.get<Object?>('/posts'));
      current = null;
      await ignored(client.get<Object?>('/posts'));
    });

    test(
      'is reported to the session of the request, not a later one',
      () async {
        final request = client.get<Object?>('/posts');
        final next = current = TestSession('next');
        await failure(request);
        expect(session.rejected, ['token']);
        expect(next.rejected, isEmpty);
      },
    );

    test('is not one that another server refused after a redirect', () async {
      client.dio.httpClientAdapter = _RedirectAdapter();
      final error = await failure(client.get<Object?>('/files/1'));
      expect(error.statusCode, 401);
      expect(session.rejected, isEmpty);
    });

    test('is left to an interceptor that refreshes it', () async {
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onError: (error, handler) async {
            session.token = 'fresh';
            status = 200;
            handler.resolve(
              await client.dio.fetch<Object?>(error.requestOptions),
            );
          },
        ),
      );
      final response = await client.get<Object?>('/posts');
      expect(response.statusCode, 200);
      expect(session.rejected, isEmpty);
    });
  });

  group('the session of a request', () {
    late ApiHttpClient client;
    late List<Object?> sent;
    TestSession? current;

    setUp(() {
      current = null;
      sent = [];
      client = ApiHttpClient(
        baseUrl: 'https://example.invalid',
        session: () => current,
      );
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            sent.add(options.headers['Authorization']);
            handler.resolve(
              Response<Object?>(requestOptions: options, statusCode: 200),
            );
          },
        ),
      );
      addTearDown(client.dio.close);
    });

    test('is the one that is open when the request is made', () async {
      final guest = client.get<Object?>('/posts');
      current = TestSession('a');
      final first = client.get<Object?>('/posts');
      current = TestSession('b');
      await Future.wait([guest, first]);
      expect(sent, [null, 'Bearer a']);
    });

    test('that has ended stops its request', () async {
      final session = current = TestSession('a');
      final request = client.post<Object?>('/posts');
      session.hasEnded = true;
      current = TestSession('b');

      await expectLater(
        request,
        throwsA(
          isA<ApiException>().having((e) => e.sessionEnded, 'ended', isTrue),
        ),
      );
      expect(sent, isEmpty);
    });

    test('stays with a retry of the request', () async {
      current = TestSession('a');
      final first = await client.dio.get<Object?>('/posts');
      current = TestSession('b');
      await client.dio.fetch<Object?>(first.requestOptions);
      expect(sent, ['Bearer a', 'Bearer a']);
    });

    test('is none for a request that is not user scoped', () async {
      current = TestSession('a');
      await client.post<Object?>('/login', userScoped: false);
      expect(sent, [null]);
    });
  });

  test('a request cancelled with its session says so', () async {
    final client = ApiHttpClient(baseUrl: 'https://example.invalid');
    addTearDown(client.dio.close);
    client.dio.httpClientAdapter = _StatusAdapter(null);
    final request = client.get<Object?>('/posts');
    final expectation = expectLater(
      request,
      throwsA(
        isA<ApiException>().having((e) => e.sessionEnded, 'ended', isTrue),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    client.cancelUserScope();
    await expectation;
  });
}

/// Answers like a file server that the API redirected to.
class _RedirectAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString('No.', 401)
    ..redirects = [
      RedirectRecord(302, 'GET', Uri.parse('https://files.invalid/1')),
    ];

  @override
  void close({bool force = false}) {}
}

/// Answers with the given status, or never.
class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter(this.status);

  final int Function()? status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final status = this.status;
    if (status == null) return Completer<ResponseBody>().future;
    return Future.value(
      ResponseBody.fromString(
        '{"message": "Unauthenticated."}',
        status(),
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
  }

  @override
  void close({bool force = false}) {}
}
