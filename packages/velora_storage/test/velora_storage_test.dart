import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora_storage/velora_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initialize supports repeated and concurrent calls', () async {
    SharedPreferences.setMockInitialValues({'existing': 'value'});
    final services = await Future.wait([
      VeloraStorageService.initialize(),
      VeloraStorageService.initialize(),
    ]);

    expect(services[0], isNot(same(services[1])));
    expect(services[0].get<String>('existing'), 'value');
    expect(services[1].get<String>('existing'), 'value');
  });

  test(
    'InMemoryStorage implements token store without disk initialization',
    () async {
      final VeloraTokenStore storage = await InMemoryStorage().init();
      expect(await storage.getToken(), isNull);
      await storage.setToken('token');
      expect(await storage.getToken(), 'token');
      await storage.clearToken();
      expect(await storage.getToken(), isNull);
    },
  );

  test('InMemoryStorage handles secure values', () async {
    final storage = await InMemoryStorage().init();
    await storage.setSecure('key', 'value');
    expect(await storage.getSecure('key'), 'value');
    await storage.removeSecure('key');
    expect(await storage.getSecure('key'), isNull);
  });
}
