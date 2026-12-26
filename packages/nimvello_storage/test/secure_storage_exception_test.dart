import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('every operation reports unavailability as a type', () async {
    SharedPreferences.setMockInitialValues({});
    final failure = PlatformException(code: 'anything');
    messenger.setMockMethodCallHandler(channel, (_) async => throw failure);
    final storage = await StorageService(
      secureStorage: const FlutterSecureStorage(),
    ).init();

    Matcher unavailable(SecureStorageOperation operation) => throwsA(
      isA<SecureStorageException>()
          .having((e) => e.operation, 'operation', operation)
          .having((e) => e.cause, 'cause', isA<PlatformException>()),
    );
    await expectLater(
      storage.getToken(),
      unavailable(SecureStorageOperation.read),
    );
    await expectLater(
      storage.setToken('t'),
      unavailable(SecureStorageOperation.write),
    );
    await expectLater(
      storage.clearToken(),
      unavailable(SecureStorageOperation.delete),
    );
  });
}
