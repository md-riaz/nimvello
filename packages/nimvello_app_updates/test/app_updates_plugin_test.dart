import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';
import 'package:nimvello_app_updates/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Nimvello.reset);

  test('the plugin registers the store updates of its arguments', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await Nimvello.testBoot(
      plugins: [
        NimvelloAppUpdatesPlugin(androidPackageName: 'com.example.app'),
      ],
    );

    expect(NimvelloAppUpdates.updates, isA<StoreAppUpdates>());
    expect(NimvelloAppUpdates.updates.storeLinks, hasLength(2));
  });

  test('testBoot installs a fake', () async {
    final updates = FakeAppUpdates()..offer = FakeAppUpdates.available;

    await Nimvello.testBoot(
      plugins: [NimvelloAppUpdatesPlugin(updates: updates)],
    );
    final offer = await NimvelloAppUpdates.updates.check();

    expect(NimvelloAppUpdates.updates, same(updates));
    expect(offer.status, UpdateStatus.available);
    expect(updates.calls, [UpdateOperation.check]);
  });

  test('a store that cannot be opened is a typed failure', () async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final updates = StoreAppUpdates(
      adapter: null,
      storeLinks: [Uri.parse('https://example.com/app')],
    );
    addTearDown(updates.dispose);

    await expectLater(
      updates.openStore(),
      throwsA(
        isA<AppUpdateException>().having(
          (error) => NimvelloFailure.from(error),
          'failure',
          isA<UnexpectedFailure>(),
        ),
      ),
    );
  });

  test('the fake fails as the contract does', () async {
    final updates = FakeAppUpdates()..failure = 'offline';

    await expectLater(
      updates.download(FakeAppUpdates.available),
      throwsA(isA<AppUpdateException>()),
    );
  });
}
