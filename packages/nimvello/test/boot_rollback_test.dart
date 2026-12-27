import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('a boot that fails in a plugin can be retried from scratch', () async {
    final first = _ServicePlugin();
    await expectLater(
      Nimvello.testBoot(plugins: [first, _FailingPlugin()]),
      throwsStateError,
    );

    expect(Nimvello.isBooted, isFalse);
    expect(Nimvello.plugins, isEmpty);
    expect(Get.isRegistered<AuthService>(), isFalse);
    expect(Get.isRegistered<ApiHttpClient>(), isFalse);
    expect(Get.isRegistered<_Service>(), isFalse);

    final storage = FakeStorage();
    final second = _ServicePlugin();
    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Retry',
        apiBaseUrl: 'http://retry.test',
      ),
      storage: storage,
      plugins: [second],
    );

    expect((Nimvello.api as NimvelloApiService).config.appName, 'Retry');
    expect(Nimvello.storage, same(storage));
    expect(Nimvello.api.onUnauthorized, isNotNull);
    expect(Get.find<_Service>(), same(second.service));
  });

  test('a lazy service of a failed boot is built by the retry', () async {
    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(
        Nimvello.boot(
          config: const NimvelloConfig(appName: 'A', apiBaseUrl: 'http://a'),
          storage: FakeStorage(),
          plugins: [_LazyPlugin(attempt), _FailingPlugin()],
        ),
        throwsStateError,
      );
    }
    await Nimvello.boot(
      config: const NimvelloConfig(appName: 'A', apiBaseUrl: 'http://a'),
      storage: FakeStorage(),
      plugins: [_LazyPlugin(2)],
    );

    expect(Get.find<_Lazy>().attempt, 2);
  });
}

class _Service {}

class _Lazy {
  final int attempt;

  _Lazy(this.attempt);
}

class _ServicePlugin extends NimvelloPlugin {
  final service = _Service();

  @override
  String get name => 'service';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.put<_Service>(service);
}

class _LazyPlugin extends NimvelloPlugin {
  final int attempt;

  _LazyPlugin(this.attempt);

  @override
  String get name => 'lazy';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.lazyPut<_Lazy>(() => _Lazy(attempt));
}

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('broken plugin');
}
