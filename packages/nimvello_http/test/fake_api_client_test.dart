import 'dart:typed_data';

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
    expect(
      () => api.upload<int>('/media', parser: (_) => 0),
      throwsArgumentError,
    );
  });
}
