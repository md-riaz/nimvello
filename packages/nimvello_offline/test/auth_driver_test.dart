import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

/// Refuses `/refused` with a 401 and accepts the rest.
class _Server implements HttpClientAdapter {
  final sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.path);
    return ResponseBody.fromString(
      jsonEncode(const <String, Object?>{}),
      options.path == '/refused' ? 401 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

base class _PostsLogin extends FakeAuthDriver {
  _PostsLogin() : super(http: const HttpAuth());

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    await Nimvello.api.post<Object?>('/session', data: {'password': 'x'});
    return super.signIn(credentials, sink);
  }
}

class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => throw DioException.connectionError(
    requestOptions: options,
    reason: 'offline',
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(Nimvello.reset);

  test('a 401 keeps the writes of a driver without HTTP', () async {
    final driver = FakeAuthDriver();
    await Nimvello.testBoot(
      authDriver: driver,
      plugins: [NimvelloOfflinePlugin(source: ToggleConnectivitySource())],
    );
    await Nimvello.login('me');
    final server = _Server();
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
    final queue = NimvelloOffline.queue;

    for (final path in ['/refused', '/next']) {
      await queue.enqueue(
        OfflineRequest(
          id: path,
          method: 'POST',
          path: path,
          createdAt: DateTime(2026),
        ),
      );
    }
    await queue.flush();

    expect(server.sent, ['/refused']);
    expect(queue.pending.map((r) => r.path), ['/refused', '/next']);
    expect(Nimvello.auth.check, isTrue);
  });

  test('a sign-in of a custom HTTP driver is never queued', () async {
    final driver = _PostsLogin();
    await Nimvello.testBoot(
      authDriver: driver,
      plugins: [NimvelloOfflinePlugin(source: ToggleConnectivitySource())],
    );
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = _Offline();

    await expectLater(Nimvello.login('me'), throwsA(isA<ApiException>()));
    await Future<void>.delayed(Duration.zero);
    expect(NimvelloOffline.queue.pending, isEmpty);

    await expectLater(
      Nimvello.api.post<Object?>('/things'),
      throwsA(isA<ApiException>()),
    );
    await Future<void>.delayed(Duration.zero);
    expect(NimvelloOffline.queue.pending.map((r) => r.path), ['/things']);
  });
}
