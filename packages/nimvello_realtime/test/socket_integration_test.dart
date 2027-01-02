import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:nimvello_realtime/nimvello_realtime.dart';

void main() {
  test(
    'public connection uses native headers and replaces socket on resume',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <WebSocket>[];
      final headers = <String?>[];
      final received = Completer<Object>();
      final requests = server.listen((request) async {
        headers.add(request.headers.value(HttpHeaders.authorizationHeader));
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        socket.listen((frame) {
          if (!received.isCompleted) received.complete(frame);
        });
        socket.add('connection-${sockets.length}');
      });
      var token = 'synthetic-first';
      final connection = const WebSocketRealtime().connection(
        endpoint: Uri.parse('ws://${server.address.address}:${server.port}'),
        tokenProvider: () => token,
      );
      final frames = StreamIterator(connection.messages);
      try {
        connection.connect();
        expect(await frames.moveNext(), isTrue);
        expect(frames.current, 'connection-1');
        connection.send('synthetic-payload');
        expect(await received.future, 'synthetic-payload');
        token = 'synthetic-replaced';
        connection.resume();
        expect(await frames.moveNext(), isTrue);
        expect(frames.current, 'connection-2');
        expect(headers, [
          'Bearer synthetic-first',
          'Bearer synthetic-replaced',
        ]);
        await connection.close();
        expect(await frames.moveNext(), isFalse);
        expect(connection.state, RealtimeState.closed);
      } finally {
        await frames.cancel();
        await connection.close();
        for (final socket in sockets) {
          await socket.close();
        }
        await requests.cancel();
        await server.close(force: true);
      }
    },
  );
}
