import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_media/nimvello_media.dart';

void main() {
  tearDown(Nimvello.reset);

  final attachment = MediaAttachment.memory(
    bytes: Uint8List.fromList([1]),
    name: 'a.txt',
  );

  test('uploads through the app client by default', () async {
    final api = FakeApiClient()
      ..reply('POST', '/api/media', {'url': 'https://x/a'});
    await Nimvello.testBoot(api: api);

    await LaravelMediaAdapter().upload(attachment);

    expect(api.requests.single.path, '/api/media');
  });

  test('keeps an upload whose uuid is not a string', () async {
    final api = FakeApiClient()
      ..reply('POST', '/api/media', {'url': 'https://x/a', 'uuid': 5});

    final result = await LaravelMediaAdapter(api: api).upload(attachment);

    expect(result.mediaUuid, '5');
  });

  test('reads a flat record and an enveloped one', () async {
    final record = {'id': 4, 'uuid': 'u', 'original_url': 'https://x/a'};
    for (final body in [
      record,
      {'data': record},
    ]) {
      final api = FakeApiClient()..reply('POST', '/api/media', body);

      final result = await LaravelMediaAdapter(api: api).upload(attachment);

      expect(result.url, 'https://x/a');
      expect(result.mediaId, '4');
      expect(result.meta, record);
    }
  });

  test('reads a flat record next to an unrelated data key', () async {
    for (final data in [<Object?>[], null]) {
      final body = {'url': 'https://x/a', 'data': data};
      final api = FakeApiClient()..reply('POST', '/api/media', body);

      final result = await LaravelMediaAdapter(api: api).upload(attachment);

      expect(result.url, 'https://x/a');
      expect(result.meta, body);
    }
  });

  test('reads the same record through a Dio of its own', () async {
    final record = {'id': 4, 'original_url': 'https://x/a'};
    for (final (body, meta) in [
      (record, record),
      ({'data': record}, record),
      ({'url': 'https://x/b', 'data': <Object?>[]}, null),
    ]) {
      final dio = Dio()..httpClientAdapter = _JsonAdapter(body);

      final result = await LaravelMediaAdapter(dio: dio).upload(attachment);

      expect(result.meta, meta ?? body);
    }
  });

  test(
    'a failed request through a Dio of its own is a typed failure',
    () async {
      for (final (status, failure) in [
        (401, isA<UnauthorizedFailure>()),
        (422, isA<ValidationFailure>()),
        (null, isA<NetworkFailure>()),
      ]) {
        final dio = Dio()
          ..httpClientAdapter = _JsonAdapter(
            <String, Object?>{},
            status: status,
          );

        await expectLater(
          LaravelMediaAdapter(dio: dio).upload(attachment),
          throwsA(
            isA<ApiException>().having(
              (e) => e.toFailure(),
              'failure',
              failure,
            ),
          ),
        );
      }
    },
  );

  test('throws a MediaUploadException for an answer without a URL', () async {
    final api = FakeApiClient()..reply('POST', '/api/media', <Object?>[]);

    await expectLater(
      LaravelMediaAdapter(api: api).upload(attachment),
      throwsA(
        isA<MediaUploadException>().having(
          (e) => e.message,
          'message',
          contains('no usable URL'),
        ),
      ),
    );
  });
}

class _JsonAdapter implements HttpClientAdapter {
  _JsonAdapter(this.body, {this.status = 200});

  final Object? body;

  /// `null` for a server that can't be reached.
  final int? status;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();
    final status = this.status;
    if (status == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
