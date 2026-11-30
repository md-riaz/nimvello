import 'package:flutter_test/flutter_test.dart';
import 'package:velora_storage/velora_storage.dart';

void main() {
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
