import 'package:dio/dio.dart' as dio;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() async {
    await Nimvello.reset();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('an app without a usable keyring boots signed out', () async {
    SharedPreferences.setMockInitialValues({
      'velora.auth.user': '{"id":7,"name":"Ada"}',
    });
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'Libsecret error'),
    );

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Keyring',
        apiBaseUrl: 'https://api.test',
        notifications: NotificationConfig(enabled: false),
      ),
    );

    expect(Nimvello.auth.check, isFalse);
    expect(Nimvello.auth.secureStorageError.value, isNotNull);
    expect(Nimvello.storage.getJson('velora.auth.user'), isNotNull);

    final server = _Server();
    Nimvello.api.dio.httpClientAdapter = server;
    await Nimvello.api.get<Object?>('/public');
    expect(server.authorizations, [null]);
  });
}

class _Server implements dio.HttpClientAdapter {
  final List<Object?> authorizations = [];

  @override
  Future<dio.ResponseBody> fetch(
    dio.RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    authorizations.add(options.headers['Authorization']);
    return dio.ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}
