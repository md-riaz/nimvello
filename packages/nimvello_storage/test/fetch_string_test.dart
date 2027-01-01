import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  tearDown(SharedPreferences.resetStatic);

  test('fetchString reads what another isolate wrote and leaves the '
      'cache', () async {
    SharedPreferences.setMockInitialValues({'record': 'old', 'theme': 'light'});
    final storage = await StorageService.initialize();
    final platform = SharedPreferencesStorePlatform.instance;
    await platform.setValue('String', 'flutter.record', 'new');
    await platform.setValue('String', 'flutter.theme', 'dark');

    expect(await storage.fetchString('record'), 'new');

    expect(storage.get<String>('record'), 'old');
    expect(storage.get<String>('theme'), 'light');
    await platform.remove('flutter.record');
    expect(await storage.fetchString('record'), isNull);
  });

  test('the plain text fallback finds what another isolate wrote', () async {
    // No secure storage plugin runs in a test, so that every call of it fails.
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.initialize(
      allowInsecureFallback: true,
    );
    final platform = SharedPreferencesStorePlatform.instance;
    await platform.setValue('String', 'flutter.secret', 'theirs');

    expect(await storage.getSecure('secret'), 'theirs');
  });

  test('fetchString needs the prefix of the app', () async {
    SharedPreferences.setPrefix('app.');
    SharedPreferences.setMockInitialValues({'app.record': 'mine'});

    final told = await StorageService.initialize(preferencesPrefix: 'app.');
    expect(await told.fetchString('record'), 'mine');

    final untold = await StorageService.initialize();
    await expectLater(
      untold.fetchString('record'),
      throwsA(isA<StorageException>()),
    );
  });
}
