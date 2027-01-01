import 'package:dio/dio.dart' as dio;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _config = NimvelloConfig(
  appName: 'Keyring',
  apiBaseUrl: 'https://api.test',
  notifications: NotificationConfig(enabled: false),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Keyring keyring;
  late _Server server;
  late List<String> hooks;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    keyring = _Keyring()..install();
    server = _Server();
    hooks = [];
  });

  tearDown(() async {
    await Nimvello.reset();
    keyring.uninstall();
  });

  Future<void> boot() async {
    await Nimvello.boot(config: _config, deferStartup: false);
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
    Get.find<LifecycleRegistry>().register(
      LogoutHook(
        id: 'test',
        onBeforeLogout: () async => hooks.add('before'),
        onLogoutDisposeHook: () async => hooks.add('dispose'),
      ),
    );
  }

  void storeAda() {
    SharedPreferences.setMockInitialValues({
      'velora.auth.user': '{"id":7,"name":"Ada"}',
    });
    keyring.values['velora.auth.token'] = 'ada';
  }

  test('an app without a usable keyring boots signed out', () async {
    storeAda();
    keyring.locked = true;

    await boot();

    expect(Nimvello.auth.check, isFalse);
    expect(Nimvello.auth.secureStorageError.value, isNotNull);
    expect(Nimvello.storage.getJson('velora.auth.user'), isNotNull);
  });

  test('a request without a session does not read the storage', () async {
    storeAda();
    keyring.locked = true;
    await boot();
    final reads = keyring.reads;

    await Nimvello.api.get<Object?>('/public');

    expect(server.sent, [('/public', null)]);
    expect(keyring.reads, reads);
  });

  test('a keyring locked mid-run fails only the session requests', () async {
    await boot();
    await Nimvello.login({'email': 'ada@test'});
    keyring.locked = true;
    final reads = keyring.reads;
    server.sent.clear();

    await Nimvello.api.post<Object?>('/password/reset', userScoped: false);
    expect(server.sent, [('/password/reset', null)]);
    expect(keyring.reads, reads);
    expect(Nimvello.auth.secureStorageError.value, isNull);

    await expectLater(
      Nimvello.api.get<Object?>('/posts'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.cause,
          'cause',
          isA<SecureStorageException>(),
        ),
      ),
    );
    expect(
      Nimvello.auth.secureStorageError.value?.operation,
      SecureStorageOperation.read,
    );

    // The session stays: nobody can sign in over it.
    await expectLater(
      Nimvello.login({'email': 'ada@test'}),
      throwsA(isA<AlreadySignedInException>()),
    );
    expect(
      server.sent.map((request) => request.$1),
      isNot(contains('/auth/login')),
    );
    expect(Nimvello.auth.check, isTrue);

    keyring.locked = false;
    await Nimvello.api.get<Object?>('/posts');
    expect(server.sent.last, ('/posts', 'Bearer ada'));
  });

  test('somebody else signing in ends what the stored user left', () async {
    storeAda();
    keyring.locked = true;
    await boot();
    keyring.locked = false;
    server.user = '{"id":8,"name":"Bob"}';

    await Nimvello.login({'email': 'bob@test'});

    expect(hooks, ['before', 'dispose']);
    expect(Nimvello.user?.toJson()['id'], 8);
    expect(storedUser()?['id'], 8);
  });

  test('the stored user signing in again keeps what is theirs', () async {
    storeAda();
    keyring.locked = true;
    await boot();
    keyring.locked = false;
    server.user = '{"id":7,"name":"Ada"}';

    await Nimvello.login({'email': 'ada@test'});

    expect(hooks, isEmpty);
  });

  test('a still locked keyring refuses somebody else untouched', () async {
    storeAda();
    keyring.locked = true;
    await boot();
    server.user = '{"id":8,"name":"Bob"}';

    await expectLater(
      Nimvello.login({'email': 'bob@test'}),
      throwsA(isA<SecureStorageException>()),
    );

    expect(hooks, isEmpty);
    expect(keyring.values['velora.auth.token'], 'ada');
    expect(Nimvello.storage.getJson('velora.auth.user')?['id'], 7);
  });
}

/// The user of the session record.
Map<String, dynamic>? storedUser() =>
    Nimvello.storage.getJson('nimvello.auth.session')?['user']
        as Map<String, dynamic>?;

/// The platform's secure storage, which can be locked.
class _Keyring {
  static const _channel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );

  final Map<String, String> values = {};
  bool locked = false;
  int reads = 0;

  void install() => _handle((call) async {
    if (call.method == 'read') reads++;
    if (locked) throw PlatformException(code: 'KeyringLocked');
    final arguments = call.arguments as Map;
    final key = arguments['key'] as String;
    switch (call.method) {
      case 'write':
        values[key] = arguments['value'] as String;
      case 'delete':
        values.remove(key);
      case 'read':
        return values[key];
    }
    return null;
  });

  void uninstall() => _handle(null);

  void _handle(Future<Object?> Function(MethodCall)? handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, handler);
}

class _Server implements dio.HttpClientAdapter {
  final List<(String, Object?)> sent = [];
  String user = '{"id":7,"name":"Ada"}';

  @override
  Future<dio.ResponseBody> fetch(
    dio.RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add((options.path, options.headers['Authorization']));
    return dio.ResponseBody.fromString(
      options.path == '/auth/login' ? '{"token":"ada","user":$user}' : '{}',
      200,
      headers: {
        dio.Headers.contentTypeHeader: [dio.Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
