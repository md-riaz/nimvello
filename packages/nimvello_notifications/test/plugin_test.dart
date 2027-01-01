import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('the service starts after boot and stops in a logout hook', () async {
    final notify = FakeNotificationService();
    await Nimvello.testBoot(
      authDriver: FakeAuthDriver(),
      plugins: [NimvelloNotificationsPlugin(service: notify)],
    );
    expect(NimvelloNotifications.notify, same(notify));
    expect(notify.initCalls, isEmpty, reason: 'a guest has nothing to load');

    await Nimvello.login('credentials');
    expect(notify.initCalls, [true]);

    expect(await Nimvello.logout(), isA<Clean>());
    expect(notify.disposals, 1);
    expect(notify.forgets, 0);
  });

  test('a disabled plugin starts nothing', () async {
    final notify = FakeNotificationService();
    await Nimvello.testBoot(
      authDriver: FakeAuthDriver(),
      plugins: [
        NimvelloNotificationsPlugin(
          service: notify,
          config: const NotificationConfig(enabled: false),
        ),
      ],
    );

    await Nimvello.login('credentials');

    expect(notify.initCalls, isEmpty);
  });

  test('a boot that fails after the plugin leaves nothing of it', () async {
    final notify = FakeNotificationService();

    await expectLater(
      Nimvello.testBoot(
        plugins: [
          NimvelloNotificationsPlugin(service: notify),
          _FailingPlugin(),
        ],
      ),
      throwsStateError,
    );

    expect(notify.abandons, 1);
    expect(Get.isRegistered<NotificationService>(), isFalse);
    expect(Get.isRegistered<NotificationRepository>(), isFalse);
    expect(Get.isRegistered<NotificationRemoteDataSource>(), isFalse);
  });

  test('a tap is checked against the permissions of the app', () async {
    await Nimvello.testBoot(
      permission: FakePermissionService(permissions: ['view']),
      plugins: [NimvelloNotificationsPlugin()],
    );
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));

    bool canOpen(String permission) => NimvelloNotifications.notify
        .canHandleNotification(_notification(permission: permission));

    expect(canOpen('view'), isTrue);
    expect(canOpen('delete'), isFalse);
  });

  test('a tap routes through the navigation of the app', () async {
    final nav = FakeNav();
    await Nimvello.testBoot(nav: nav, plugins: [NimvelloNotificationsPlugin()]);
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));

    await NimvelloNotifications.notify.handleTap(
      _notification(route: '/orders'),
    );
    await Nimvello.logout();

    expect(nav.calls, const [NavCall.to('/orders'), NavCall.offAll('/login')]);
  });
}

AppNotification _notification({String? route, String? permission}) =>
    AppNotification(
      id: '',
      type: 'test',
      title: 'Title',
      body: 'Body',
      route: route,
      permission: permission,
      createdAt: DateTime(2026),
    );

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('no');
}
