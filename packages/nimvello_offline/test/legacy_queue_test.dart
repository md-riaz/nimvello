import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/server.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
const _key = 'velora.offline.queue';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NimvelloDbPlugin database;
  late Server server;
  late ToggleConnectivitySource connection;

  Future<void> start({
    Map<String, Object> preferences = const {},
    bool locked = false,
  }) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (locked) throw PlatformException(code: 'KeyringLocked');
          return null;
        });
    SharedPreferences.setMockInitialValues(preferences);
    await _boot(database, server, connection);
    // Offline, nothing has used the outbox yet.
    await NimvelloOffline.outbox.open();
  }

  setUp(() {
    database = NimvelloDbPlugin.inMemory(schema);
    server = Server()..reachable = false;
    connection = ToggleConnectivitySource(online: false);
  });

  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<List<Map<String, Object?>>> stored() async => [
    for (final row
        in await NimvelloDb.db
            .customSelect('SELECT * FROM nimvello_outbox ORDER BY seq')
            .get())
      row.data,
  ];

  const items =
      '{"items":['
      '{"id":"1","method":"POST","path":"/notes","data":{"t":1},'
      '"createdAt":"2026-01-01T00:00:00.000","idempotencyKey":"k1"},'
      '{"id":"2","method":"PUT","path":"/notes/1","userId":"7",'
      '"idempotencyKey":"k2"},'
      '{"id":"3","method":"POST","path":"/feedback","userId":null,'
      '"userScoped":false,"idempotencyKey":"k3"}]}';

  test('moves the queue once, with ids and owners', () async {
    await start(
      preferences: {'velora.auth.user': '{"id":7}', _key: items},
      locked: true,
    );

    final rows = await stored();
    expect([for (final r in rows) r['id']], ['k1', 'k2', 'k3']);
    expect([for (final r in rows) r['owner']], ['7', '7', null]);
    expect(rows.first['body'], '{"t":1}');
    expect(rows.last['user_scoped'], 0);
    expect(Nimvello.storage.getJson(_key), isNull);

    // The queue is still there, as after a process death before its removal.
    await Nimvello.storage.set(_key, items);
    await NimvelloOffline.outbox.flush();
    await Nimvello.reset();
    await _boot(database, server, connection);
    await NimvelloOffline.outbox.open();
    expect(await stored(), hasLength(3));
  });

  test('writes that share an idempotency key are all moved, once', () async {
    const shared =
        '{"items":['
        '{"id":"1","method":"POST","path":"/orders","idempotencyKey":"k"},'
        '{"id":"2","method":"POST","path":"/orders/pay","idempotencyKey":"k"}]}';
    await start(preferences: {_key: shared});
    expect(
      [for (final r in await stored()) r['path']],
      ['/orders', '/orders/pay'],
    );
    expect((await stored()).first['id'], 'k');

    await Nimvello.storage.set(_key, shared);
    await Nimvello.reset();
    await _boot(database, server, connection);
    await NimvelloOffline.outbox.open();
    expect(await stored(), hasLength(2));
  });

  test('a write without an owner is a guest\'s without a user', () async {
    await start(preferences: {_key: items});
    expect((await stored()).first['owner'], isNull);
  });

  test('a write whose user cannot be told is dropped', () async {
    await start(
      preferences: {'velora.auth.user': '{"name":"Ada"}', _key: items},
      locked: true,
    );
    expect([for (final r in await stored()) r['id']], ['k2', 'k3']);
  });

  test('a stored value that is no JSON object is left alone', () async {
    await start(preferences: {_key: '{broken'});
    expect(await stored(), isEmpty);
    await NimvelloOffline.outbox.commit(
      local: () async {},
      op: const OutboxOp.post('/x'),
    );
    expect(await stored(), hasLength(1));
  });
}

Future<void> _boot(
  NimvelloDbPlugin database,
  Server server,
  ToggleConnectivitySource connection,
) async {
  await Nimvello.boot(
    config: const NimvelloConfig(
      appName: 'Legacy',
      apiBaseUrl: 'https://api.test',
      notifications: NotificationConfig(enabled: false),
    ),
    plugins: [
      database,
      NimvelloOfflinePlugin(source: connection),
    ],
    deferStartup: false,
  );
  (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
}
