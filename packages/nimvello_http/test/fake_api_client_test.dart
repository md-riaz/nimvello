import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_http/testing.dart';

void main() {
  test('answers as the server would and records the request', () async {
    final api = FakeApiClient()
      ..reply('get', '/posts', {
        'data': [
          {'id': 1},
        ],
        'message': 'ok',
      });

    final response = await api.get<List<Object?>>(
      '/posts',
      queryParameters: {'page': 2},
      parser: (value) => value as List<Object?>,
    );

    expect(response.data, [
      {'id': 1},
    ]);
    expect(response.message, 'ok');
    expect(api.requests.single.toString(), 'GET /posts');
    expect(api.requests.single.queryParameters, {'page': 2});
  });

  test('an error status throws what the real client throws', () async {
    final api =
        FakeApiClient(responseConfig: const ResponseConfig(messageKey: 'error'))
          ..reply('POST', '/posts', {
            'error': 'Invalid',
            'errors': {
              'title': ['Required'],
            },
          }, statusCode: 422);

    await expectLater(
      api.post<Object?>('/posts'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.message, 'message', 'Invalid')
            .having((e) => e.statusCode, 'status', 422)
            .having((e) => e.errors, 'errors', {
              'title': ['Required'],
            }),
      ),
    );
  });

  test('throws the given failure, and a parser error as unreadable', () async {
    final api = FakeApiClient()
      ..fail(
        'DELETE',
        '/posts/1',
        const ApiException(message: 'Offline', isConnectionError: true),
      )
      ..reply('PUT', '/posts/1', {'data': 'text'});

    await expectLater(
      api.delete<Object?>('/posts/1'),
      throwsA(
        isA<ApiException>().having((e) => e.isConnectionError, 'offline', true),
      ),
    );
    await expectLater(
      api.put<int>('/posts/1', parser: (value) => value as int),
      throwsA(isA<ApiException>().having((e) => e.cause, 'cause', isNotNull)),
    );
  });

  test('a request without an answer is an error', () async {
    await expectLater(
      FakeApiClient().patch<Object?>('/nothing'),
      throwsStateError,
    );
  });

  test('cancelUserScope fails what still runs, as the client does', () async {
    final fake = FakeApiClient()
      ..reply('GET', '/posts', null)
      ..reply('POST', '/login', null);
    final real = ApiHttpClient(baseUrl: 'https://api.example.test')
      ..dio.httpClientAdapter = _Adapter(null);

    Future<ApiException> cancelled(ApiClient api) {
      final request = api.get<Object?>('/posts');
      api.cancelUserScope();
      return request.then<ApiException>(
        (_) => fail('answered'),
        onError: (Object error) => error as ApiException,
      );
    }

    final expected = await cancelled(real);
    final actual = await cancelled(fake);
    expect(actual.sessionEnded, isTrue);
    expect(actual.message, expected.message);
    expect(actual.cause, expected.cause);

    final login = fake.post<Object?>('/login', userScoped: false);
    fake.cancelUserScope();
    await login;
    await fake.get<Object?>('/posts');
  });

  test('an error without a message says what the client says', () async {
    for (final body in [null, <String, Object?>{}]) {
      final fake = FakeApiClient()
        ..reply('GET', '/posts', body, statusCode: 500);
      final real = ApiHttpClient(baseUrl: 'https://api.example.test')
        ..dio.httpClientAdapter = _Adapter(500);

      Future<String> message(ApiClient api) => api
          .get<Object?>('/posts')
          .then(
            (_) => fail('answered'),
            onError: (Object error) => (error as ApiException).message,
          );

      expect(await message(fake), await message(real));
    }
  });

  test('records an upload and parses its answer', () async {
    final api = FakeApiClient()..reply('POST', '/media', {'id': 7});
    final progress = <int>[];

    final response = await api.upload<int>(
      '/media',
      bytes: Uint8List.fromList([1, 2]),
      filename: 'a.txt',
      fields: {'folder': 'x'},
      onSendProgress: (sent, total) => progress.add(sent),
      parser: (value) => (value as Map)['id'] as int,
    );

    expect(response.data, 7);
    expect(progress, [2]);
    expect(api.requests.single.file!.filename, 'a.txt');
    expect(api.requests.single.data, {'folder': 'x'});
    // A failing future, not a synchronous throw.
    final failed = api.upload<int>('/media', parser: (_) => 0);
    await expectLater(failed, throwsArgumentError);
  });
}

/// Answers with [statusCode], or never when it is null.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.statusCode);

  final int? statusCode;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => statusCode == null
      ? Completer<ResponseBody>().future
      : Future.value(ResponseBody.fromString('', statusCode!));

  @override
  void close({bool force = false}) {}
}
