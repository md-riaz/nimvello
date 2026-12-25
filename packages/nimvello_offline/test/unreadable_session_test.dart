import 'package:dio/dio.dart' as dio;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _CreateTodos extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) =>
      context.execute('CREATE TABLE todos (id TEXT PRIMARY KEY)');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late bool locked;
  late _Server server;

  setUp(() async {
    locked = true;
    server = _Server();
    // Ada's session, and a write of an earlier version that names nobody.
    SharedPreferences.setMockInitialValues({
      'velora.auth.user': '{"id":7,"name":"Ada"}',
      'velora.offline.queue':
          '{"items":[{"id":"1","method":"POST","path":"/notes",'
          '"createdAt":"2026-01-01T00:00:00.000","idempotencyKey":"k"}]}',
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (locked) throw PlatformException(code: 'KeyringLocked');
          return null;
        });
    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Keyring',
        apiBaseUrl: 'https://api.test',
        notifications: NotificationConfig(enabled: false),
      ),
      plugins: [
        NimvelloDbPlugin.inMemory(
          DbSchema.fromMigrations(
            migrations: [_CreateTodos()],
            clearOnLogout: ['todos'],
          ),
        ),
        NimvelloOfflinePlugin(source: ToggleConnectivitySource()),
      ],
      deferStartup: false,
    );
    Nimvello.api.dio.httpClientAdapter = server;
    await NimvelloDb.db.customStatement("INSERT INTO todos VALUES ('ada')");
  });

  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<int> todos() async =>
      (await NimvelloDb.db.customSelect('SELECT * FROM todos').get()).length;

  Map<String, dynamic> storedWrite() =>
      (Nimvello.storage.getJson('velora.offline.queue')!['items'] as List)
              .single
          as Map<String, dynamic>;

  test('a write of nobody known stays unassigned and unsent', () async {
    await NimvelloOffline.queue.flush();

    expect(NimvelloOffline.queue.pending.single.ownerUnknown, isTrue);
    expect(storedWrite(), isNot(contains('userId')));
    expect(server.sent, isEmpty);
  });

  test('somebody else signing in clears the data of the stored user', () async {
    locked = false;
    server.userId = 8;

    await Nimvello.login({'email': 'bob@test'});

    expect(await todos(), 0);
    expect(NimvelloOffline.queue.pending, isEmpty);
    expect(server.sent, ['/auth/login']);
  });

  test('the stored user signing in again keeps their data', () async {
    locked = false;

    await Nimvello.login({'email': 'ada@test'});

    expect(await todos(), 1);
    expect(NimvelloOffline.queue.pending.single.ownerUnknown, isTrue);
  });
}

class _Server implements dio.HttpClientAdapter {
  final List<String> sent = [];
  int userId = 7;

  @override
  Future<dio.ResponseBody> fetch(
    dio.RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options.path);
    return dio.ResponseBody.fromString(
      '{"token":"t","user":{"id":$userId,"name":"User"}}',
      200,
      headers: {
        dio.Headers.contentTypeHeader: [dio.Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
