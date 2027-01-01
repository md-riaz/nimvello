import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'support/server.dart';

void main() {
  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
  });

  test('a 401 keeps the writes of a driver without HTTP', () async {
    await Nimvello.testBoot(
      authDriver: FakeAuthDriver(),
      plugins: [
        NimvelloDbPlugin.inMemory(schema),
        NimvelloOfflinePlugin(source: ToggleConnectivitySource()),
      ],
    );
    await Nimvello.login('me');
    final server = Server()..answer = (_) => 401;
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;

    for (final path in ['/refused', '/next']) {
      await NimvelloOffline.outbox.commit(
        local: () async {},
        op: OutboxOp.post(path),
      );
    }
    await NimvelloOffline.outbox.flush();

    expect(server.lines.toSet(), {'POST /refused'});
    final entries = await NimvelloOffline.outbox.entries();
    expect(entries.map((e) => e.state), everyElement(OutboxState.pending));
    expect(entries, hasLength(2));
    expect(Nimvello.auth.check, isTrue);
  });
}
