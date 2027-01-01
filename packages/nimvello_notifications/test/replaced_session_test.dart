import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

const _ada = AuthUser(id: 1, name: 'Ada', features: ['reports']);
const _bob = AuthUser(id: 2, name: 'Bob');

void main() {
  tearDown(Nimvello.reset);

  test('a session replaced by another instance is left without deleting '
      'stored data', () async {
    final storage = FakeStorage();
    final api = _Api();
    final nav = _Nav();
    final notify = FakeNotificationService();
    await Nimvello.testBoot(
      storage: storage,
      api: api,
      nav: nav,
      plugins: [
        NimvelloNotificationsPlugin(
          service: notify,
          config: const NotificationConfig(enabled: false),
        ),
      ],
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
    notify.notifications.add(
      AppNotification.fromJson({'id': '1', 'title': 'For Ada'}),
    );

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
    notify.disposals = 0;

    await Nimvello.auth.logout();

    expect(nav.opened, ['/login']);
    expect(api.cancels, 1);
    expect(Nimvello.auth.session, isA<SignedOut>());
    expect(Nimvello.feature.enabled('reports'), isFalse);
    expect(Nimvello.feature.enabled('dark'), isTrue);
    expect(notify.notifications, isEmpty);
    expect(notify.forgets, 1);
    expect([hooks, disposed, notify.disposals], [0, 0, 0]);
    expect(await AuthService.storedSecret(storage), 'bob');
  });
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
