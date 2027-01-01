import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

const _ada = AuthUser(id: 1, name: 'Ada', features: ['reports']);
const _bob = AuthUser(id: 2, name: 'Bob');

void main() {
  tearDown(Nimvello.reset);

  test('a session replaced by another instance is left without deleting '
      'stored data', () async {
    final storage = FakeStorage();
    final api = _Api();
    final nav = _Nav();
    final session = _SessionPlugin();
    await Nimvello.testBoot(
      storage: storage,
      api: api,
      nav: nav,
      plugins: [session],
      authDriver: FakeAuthDriver(principal: _ada),
    );
    var hooks = 0;
    var disposed = 0;
    Get.find<LifecycleRegistry>().register(
      LogoutHook(id: 'cache', onBeforeLogout: () async => hooks++),
    );
    Nimvello.feature
      ..enable('dark', keepOnLogout: true)
      ..registerUserScopeDisposer(() async => disposed++);
    await Nimvello.login('ada');
    Nimvello.feature.syncFromUserFeatures(_ada.features);

    // Another isolate over the same stores: Ada leaves and Bob signs in.
    final other = await AuthService(
      api: api,
      storage: storage,
      config: const AuthConfig(),
      driver: FakeAuthDriver(principal: _bob, secret: 'bob'),
    ).init();
    await other.logout();
    await other.login('bob');
    nav.opened.clear();
    api.cancels = 0;

    await Nimvello.auth.logout();

    expect(nav.opened, ['/login']);
    expect(api.cancels, 1);
    expect(Nimvello.auth.session, isA<SignedOut>());
    expect(Nimvello.feature.enabled('reports'), isFalse);
    expect(Nimvello.feature.enabled('dark'), isTrue);
    expect(session.forgets, 1);
    expect([hooks, disposed], [0, 0]);
    expect(await AuthService.storedSecret(storage), 'bob');
  });
}

class _SessionPlugin extends NimvelloPlugin {
  int forgets = 0;

  @override
  String get name => 'session';

  @override
  Future<void> register(NimvelloContext context) async =>
      context.onSession(SessionHook(onForgetUser: () => forgets++));
}

class _Api extends FakeApiClient {
  int cancels = 0;

  @override
  void cancelUserScope([String reason = 'User session ended.']) {
    cancels++;
    super.cancelUserScope(reason);
  }
}

class _Nav implements NimvelloNav {
  final opened = <String>[];

  @override
  Future<T?>? offAll<T>(String route, {Object? arguments}) {
    opened.add(route);
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
