import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('testBoot installs a fake that repositories and sign-in use', () async {
    final api = FakeApiClient()
      ..reply('GET', '/posts', {
        'data': [
          {'title': 'Hello'},
        ],
      })
      ..reply('POST', '/auth/login', {
        'token': 'secret',
        'user': {'id': 1, 'name': 'Ada'},
      })
      ..reply('POST', '/auth/logout', null);
    await Nimvello.testBoot(api: api);

    final posts = await ApiRepository<String, int>(
      '/posts',
      (json) => json['title'] as String,
    ).index();
    await Nimvello.login({'email': 'ada@example.test'});
    await Nimvello.logout();

    expect(posts, ['Hello']);
    expect(Nimvello.api, same(api));
    expect(api.requests.map((r) => '$r'), [
      'GET /posts',
      'POST /auth/login',
      'POST /auth/logout',
    ]);
    expect(api.requests.last.token, 'secret');
    expect(api.onUnauthorized, isNotNull);
  });

  test('a supplied client is found by each type it has', () async {
    final http = ApiHttpClient(baseUrl: 'https://api.example.test');
    await Nimvello.testBoot(api: http);
    expect(Get.find<ApiHttpClient>(), same(http));
    expect(Get.isRegistered<NimvelloApiService>(), isFalse);

    await Nimvello.reset();
    final service = NimvelloApiService(
      config: NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://api.example.test',
      ),
      storage: FakeStorage(),
    );
    await Nimvello.testBoot(api: service);
    expect(Get.find<NimvelloApiService>(), same(service));
    expect(Get.find<ApiHttpClient>(), same(service));

    await Nimvello.reset();
    await Nimvello.testBoot(api: FakeApiClient());
    expect(Get.isRegistered<ApiHttpClient>(), isFalse);
  });

  test('a retried boot attaches an interceptor to the client once', () async {
    final api = ApiHttpClient(baseUrl: 'https://api.example.test');
    final interceptor = ApiLogInterceptor();
    final config = NimvelloConfig(
      appName: 'Test',
      apiBaseUrl: 'https://api.example.test',
      notifications: const NotificationConfig(enabled: false),
    );
    Future<void> attempt(List<NimvelloPlugin> plugins) => Nimvello.boot(
      config: config,
      api: api,
      storage: FakeStorage(),
      interceptors: [interceptor],
      plugins: plugins,
      deferStartup: false,
    );
    await expectLater(attempt([_FailingPlugin()]), throwsStateError);
    await attempt([]);

    expect(api.dio.interceptors.where((i) => i == interceptor), hasLength(1));
  });

  test('a repository takes a client in its constructor', () async {
    final api = FakeApiClient()..reply('DELETE', '/posts/3', null);

    await ApiRepository<String, int>('/posts', (_) => '', api: api).destroy(3);

    expect(api.requests.single.path, '/posts/3');
  });

  group('the media adapter', () {
    final attachment = MediaAttachment.memory(
      bytes: Uint8List.fromList([1]),
      name: 'a.txt',
    );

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
  });
}

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('no');
}

class _JsonAdapter implements HttpClientAdapter {
  _JsonAdapter(this.body);

  final Object? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
