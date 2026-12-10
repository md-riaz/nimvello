import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

void main() {
  for (final method in ['GET', 'POST']) {
    test(
      'maps real ApiHttpClient $method cursor pages in host callback',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final events = [
          {'id': 1, 'cursor': 'opaque/1'},
          {'id': 2, 'cursor': 'opaque/2'},
        ];
        final requests = <String>[];
        final serving = server.forEach((request) async {
          requests.add(request.method);
          final body = request.method == 'POST'
              ? jsonDecode(await utf8.decoder.bind(request).join())
                    as Map<String, dynamic>
              : const <String, dynamic>{};
          final cursor = request.method == 'GET'
              ? request.uri.queryParameters['cursor']
              : body['cursor'] as String?;
          final start = cursor == null
              ? 0
              : events.indexWhere((e) => e['cursor'] == cursor) + 1;
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'success': true,
                'data': {
                  'events': events.skip(start).take(1).toList(),
                  'nextCursor': start < events.length
                      ? events[start]['cursor']
                      : cursor,
                  'hasMore': start < events.length - 1,
                },
              }),
            );
          await request.response.close();
        });
        final client = ApiHttpClient(
          baseUrl: 'http://127.0.0.1:${server.port}',
        );
        addTearDown(() async {
          client.dio.close(force: true);
          await server.close(force: true);
          await serving;
        });
        String? cursor;
        final accepted = <int>[];
        final poller = RealtimePoller<int>(
          transport: RealtimeTransport.polling,
          fetch: (value) async {
            final response = method == 'GET'
                ? await client.get<Map<String, dynamic>>(
                    '/events',
                    queryParameters: value == null ? null : {'cursor': value},
                    parser: (raw) => Map<String, dynamic>.from(raw as Map),
                  )
                : await client.post<Map<String, dynamic>>(
                    '/events',
                    data: value == null ? const {} : {'cursor': value},
                    parser: (raw) => Map<String, dynamic>.from(raw as Map),
                  );
            final data = response.data!;
            return RealtimePage(
              events: (data['events'] as List)
                  .map((raw) => (raw as Map)['id'] as int)
                  .toList(),
              nextCursor: data['nextCursor'] as String?,
              hasMore: data['hasMore'] as bool,
            );
          },
          accept: (event) async => accepted.add(event),
          readCursor: () async => cursor,
          writeCursor: (value) async => cursor = value,
        );
        await poller.poll();
        poller.close();
        expect(accepted, [1, 2]);
        expect(cursor, 'opaque/2');
        expect(requests, [method, method]);
      },
    );
  }
}
