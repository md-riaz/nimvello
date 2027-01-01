import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'support/test_session.dart';

void main() {
  test('a token that cannot be read fails the request', () async {
    final failure = Exception('locked');
    final client = ApiHttpClient(
      baseUrl: 'https://api.invalid',
      session: () => TestSession.reading(() async => throw failure),
    );
    final adapter = _Adapter();
    client.dio.httpClientAdapter = adapter;

    await expectLater(
      client.get<Object?>('/me').timeout(const Duration(seconds: 5)),
      throwsA(isA<ApiException>().having((e) => e.cause, 'cause', failure)),
    );
    expect(adapter.sent, isEmpty);
  });

  group('the bearer token', () {
    Future<Object?> sentTo(String path, {List<Uri> trusted = const []}) async {
      final client = ApiHttpClient(
        baseUrl: 'https://api.invalid/v1',
        session: () => TestSession('secret'),
        trustedOrigins: trusted,
      );
      final adapter = _Adapter();
      client.dio.httpClientAdapter = adapter;
      await client.get<Object?>(path);
      return adapter.sent.single.headers['Authorization'];
    }

    test('goes to the base URL origin', () async {
      expect(await sentTo('/me'), 'Bearer secret');
      expect(await sentTo('https://api.invalid:443/me'), 'Bearer secret');
    });

    test('does not go to another host, scheme, or port', () async {
      expect(await sentTo('https://files.invalid/a'), isNull);
      expect(await sentTo('http://api.invalid/a'), isNull);
      expect(await sentTo('https://api.invalid:8443/a'), isNull);
    });

    test('goes to an origin the app trusts', () async {
      final trusted = [Uri.parse('https://files.invalid')];
      expect(
        await sentTo('https://files.invalid/a', trusted: trusted),
        'Bearer secret',
      );
      expect(await sentTo('http://files.invalid/a', trusted: trusted), isNull);
    });
  });

  group('timeouts', () {
    Future<RequestOptions> optionsFor(
      Future<Object?> Function(ApiHttpClient client) request, {
      ApiHttpClient? client,
    }) async {
      final api = client ?? ApiHttpClient(baseUrl: 'https://api.invalid');
      final adapter = _Adapter();
      api.dio.httpClientAdapter = adapter;
      await request(api);
      return adapter.sent.single;
    }

    test('have defaults', () async {
      final options = await optionsFor((c) => c.post('/a', data: {'a': 1}));
      expect(options.connectTimeout, const Duration(seconds: 15));
      expect(options.receiveTimeout, const Duration(seconds: 30));
      expect(options.sendTimeout, const Duration(seconds: 30));
    });

    test('do not cut off an upload', () async {
      final options = await optionsFor(
        (c) => c.post('/a', data: FormData.fromMap({'a': 1})),
      );
      expect(options.connectTimeout, const Duration(seconds: 15));
      expect(options.sendTimeout, Duration.zero);
      expect(options.receiveTimeout, Duration.zero);
    });

    test('do not cut off a stream that stays silent', () async {
      final options = await optionsFor(
        (c) => c.dio.get<Object?>(
          '/events',
          options: Options(responseType: ResponseType.stream),
        ),
      );
      expect(options.connectTimeout, const Duration(seconds: 15));
      expect(options.receiveTimeout, Duration.zero);
    });

    test('can be configured, and set per request', () async {
      ApiHttpClient configured() => ApiHttpClient(
        baseUrl: 'https://api.invalid',
        connectTimeout: const Duration(seconds: 1),
        receiveTimeout: null,
      );
      final options = await optionsFor(
        (c) => c.get('/a'),
        client: configured(),
      );
      expect(options.connectTimeout, const Duration(seconds: 1));
      expect(options.receiveTimeout, isNull);

      final explicit = await optionsFor(
        (c) => c.dio.post<Object?>(
          '/a',
          data: FormData.fromMap({'a': 1}),
          options: Options(sendTimeout: const Duration(minutes: 9)),
        ),
      );
      expect(explicit.sendTimeout, const Duration(minutes: 9));
    });
  });

  group('RetryInterceptor', () {
    late ApiHttpClient client;
    late _Adapter adapter;

    void build({bool retryNonIdempotent = false}) {
      client = ApiHttpClient(
        baseUrl: 'https://api.invalid',
        interceptors: [
          RetryInterceptor(
            delay: Duration.zero,
            retryNonIdempotent: retryNonIdempotent,
          ),
        ],
      );
      adapter = _Adapter(failures: 1);
      client.dio.httpClientAdapter = adapter;
    }

    setUp(build);

    test('retries a safe method', () async {
      await client.get<Object?>('/a');
      expect(adapter.sent, hasLength(2));
    });

    test('does not repeat a write that may have arrived', () async {
      for (final write in [
        () => client.post<Object?>('/a'),
        () => client.put<Object?>('/a'),
        () => client.patch<Object?>('/a'),
        () => client.delete<Object?>('/a'),
      ]) {
        build();
        await expectLater(write(), throwsA(isA<ApiException>()));
        expect(adapter.sent, hasLength(1));
      }
    });

    test('does not take an automatic key as opting in', () async {
      await expectLater(
        client.dio.post<Object?>(
          '/a',
          options: Options(
            headers: {'Idempotency-Key': 'k1'},
            extra: {RetryInterceptor.autoKeyExtra: true},
          ),
        ),
        throwsA(isA<DioException>()),
      );
      expect(adapter.sent, hasLength(1));
    });

    test('repeats a write that opts in', () async {
      await client.dio.post<Object?>(
        '/a',
        options: Options(headers: {'idempotency-key': 'k1'}),
      );
      expect(adapter.sent, hasLength(2));
      build();
      await client.dio.post<Object?>(
        '/a',
        options: Options(extra: {RetryInterceptor.retryKey: true}),
      );
      expect(adapter.sent, hasLength(2));
      build(retryNonIdempotent: true);
      await client.post<Object?>('/a');
      expect(adapter.sent, hasLength(2));
    });

    test('sends a multipart body again', () async {
      build(retryNonIdempotent: true);
      final directory = await Directory.systemTemp.createTemp('retry');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/a.txt')..writeAsStringSync('hello');
      await client.upload('/a', filePath: file.path, parser: (v) => v);
      expect(adapter.bodies, hasLength(2));
      expect(adapter.bodies.last, adapter.bodies.first);
    });

    test('keeps the first error if the body cannot be sent again', () async {
      build(retryNonIdempotent: true);
      var read = false;
      final form = FormData.fromMap({
        'file': MultipartFile.fromStream(() {
          if (read) throw StateError('already read');
          read = true;
          return Stream.value([1]);
        }, 1),
      });
      await expectLater(
        client.post<Object?>('/a', data: form),
        throwsA(
          isA<ApiException>().having((e) => e.isConnectionError, 'first', true),
        ),
      );
    });
  });

  test('bytes can be uploaded without a file', () async {
    final client = ApiHttpClient(baseUrl: 'https://api.invalid');
    final adapter = _Adapter();
    client.dio.httpClientAdapter = adapter;
    await client.upload(
      '/a',
      parser: (v) => v,
      bytes: Uint8List.fromList('hello'.codeUnits),
      filename: 'a.txt',
    );
    final body = String.fromCharCodes(adapter.bodies.single);
    expect(body, contains('filename="a.txt"'));
    expect(body, contains('hello'));
  });

  test('an upload of a missing file throws an ApiException', () async {
    final client = ApiHttpClient(baseUrl: 'https://api.invalid');
    await expectLater(
      client.upload('/a', filePath: '/no/such/file', parser: (v) => v),
      throwsA(isA<ApiException>().having((e) => e.cause, 'cause', isNotNull)),
    );
  });

  group('a response that cannot be decoded', () {
    Future<ApiResponse<int>> answer(
      String body, {
      int Function(Object?)? parser,
    }) {
      final client = ApiHttpClient(baseUrl: 'https://api.invalid');
      client.dio.httpClientAdapter = _Adapter(body: body);
      return client.get<int>('/a', parser: parser);
    }

    test('may carry a message that is not text', () async {
      final response = await answer('{"data": 1, "message": ["a", "b"]}');
      expect(response.data, 1);
      expect(response.message, '[a, b]');
    });

    test('becomes an ApiException with its cause', () async {
      for (final request in [
        answer('{"data": "one"}'),
        answer('{"data": 1}', parser: (value) => (value as String).length),
      ]) {
        await expectLater(
          request,
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'status', 200)
                .having((e) => e.cause, 'cause', isA<TypeError>()),
          ),
        );
      }
    });
  });
}

/// Fails the first [failures] requests with a receive timeout.
class _Adapter implements HttpClientAdapter {
  _Adapter({this.failures = 0, this.body = '{}'});

  int failures;
  final String body;
  final sent = <RequestOptions>[];
  final bodies = <List<int>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    if (requestStream != null) {
      bodies.add([await for (final chunk in requestStream) ...chunk]);
    }
    if (failures > 0) {
      failures--;
      throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 1),
        requestOptions: options,
      );
    }
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
