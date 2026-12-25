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

void main() {
  tearDown(Nimvello.reset);

  test('a 401 does not stall the queue of a driver without HTTP', () async {
    final driver = FakeAuthDriver();
    await Nimvello.testBoot(
      authDriver: driver,
      plugins: [NimvelloOfflinePlugin(source: ToggleConnectivitySource())],
    );
    await Nimvello.login('me');
    final server = _Server();
    Nimvello.api.dio.httpClientAdapter = server;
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

    expect(server.sent, ['/refused', '/next']);
    expect(queue.pending, isEmpty);
    expect(Nimvello.auth.check, isTrue);
  });
}
