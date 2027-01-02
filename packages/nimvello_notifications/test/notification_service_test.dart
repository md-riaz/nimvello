import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('the replacement is the only registration', () async {
    final notify = FakeNotificationService();
    await _testBoot(notify);

    expect(NimvelloNotifications.notify, same(notify));
    expect(Get.find<NotificationService>(), same(notify));
    expect(Get.isRegistered<NimvelloNotify>(), isFalse);
  });

  test('boot, login, logout and reset use the replacement', () async {
    final notify = FakeNotificationService(token: 'token');
    await Nimvello.testBoot(
      authDriver: FakeAuthDriver(),
      plugins: [_plugin(notify)],
    );
    expect(notify.initCalls, isEmpty, reason: 'nobody is signed in');

    await Nimvello.login('credentials');
    expect(notify.initCalls, [false]);

    await Nimvello.logout();
    expect(notify.disposals, 1);

    await Nimvello.login('credentials');
    expect(notify.initCalls, [false, false]);
    expect(notify.abandons, 0);

    await Nimvello.reset();
    expect(notify.abandons, 1);
  });

  test('a failed boot abandons the service it was given', () async {
    final service = FakeNotificationService();

    await expectLater(
      _boot(service, plugins: [_FailingPlugin()]),
      throwsStateError,
    );

    expect(service.abandons, 1);
    expect(Get.isRegistered<NotificationService>(), isFalse);
  });

  test('a controller uses the fake without widgets', () async {
    final notify = FakeNotificationService(
      notifications: [_notification('1'), _notification('2')],
    );
    await _testBoot(notify);
    final controller = _InboxController(NimvelloNotifications.notify);
    final counts = <int>[];
    final subscription = controller.notify.unreadCount.listen(counts.add);
    addTearDown(subscription.cancel);

    await controller.notify.handleTap(controller.notify.notifications.first);
    expect(controller.notify.unreadCount.value, 1);
    await controller.notify.markAllAsRead();

    expect(counts, [1, 0]);
    expect(notify.tapped.single.id, '1');
    expect(notify.notifications.every((n) => n.isRead), isTrue);
  });

  test('the fake registers a token only for a started user', () async {
    final notify = FakeNotificationService(token: 'token');

    await notify.requestPermission();
    expect(notify.pushToken.value, isNull);

    await notify.initForUser(prompt: false);
    await notify.requestPermission();
    expect(notify.pushToken.value, 'token');
  });

  test('the fake records local notifications and reports presses', () async {
    final notify = FakeNotificationService();
    const press = LocalNotificationActivation(id: 'a', actionId: 'reply');
    final presses = <String?>[];
    final subscription = notify.localActions.listen(
      (a) => presses.add(a.actionId),
    );
    addTearDown(subscription.cancel);

    await notify.showLocal(id: 'a', title: 'v1', body: 'b');
    await notify.showLocal(id: 'a', title: 'v2', body: 'b', silent: true);
    expect(notify.shown.single.title, 'v2');
    await notify.cancelLocal('a');
    expect(notify.shown, isEmpty);

    notify.pressAction(press);
    await Future<void>.delayed(Duration.zero);
    expect(presses, isEmpty, reason: 'not started');

    await notify.initForUser();
    notify.pressAction(press);
    notify.pressAction(press);
    await Future<void>.delayed(Duration.zero);
    expect(presses, ['reply']);
  });

  test('the fake forgets an unheard press at logout', () async {
    final notify = FakeNotificationService();
    await notify.initForUser();
    notify.pressAction(
      const LocalNotificationActivation(id: 'a', actionId: 'reply'),
    );
    await notify.disposeForUser();

    final presses = <LocalNotificationActivation>[];
    final subscription = notify.localActions.listen(presses.add);
    addTearDown(subscription.cancel);
    await Future<void>.delayed(Duration.zero);

    expect(presses, isEmpty);
  });

  test('the fake gives a press to nobody but its user', () async {
    await Nimvello.testBoot();
    addTearDown(Nimvello.reset);
    final notify = FakeNotificationService();
    await notify.initLocal();
    await notify.showLocal(id: 'guest', title: 'T', body: 'B');
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    await notify.showLocal(id: 'ada', title: 'T', body: 'B');
    final presses = <LocalNotificationActivation>[];
    final subscription = notify.localActions.listen(presses.add);
    addTearDown(subscription.cancel);

    notify.pressAction(
      const LocalNotificationActivation(id: 'guest', actionId: 'open'),
    );
    notify.pressAction(
      const LocalNotificationActivation(id: 'ada', actionId: 'open'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(presses.single.id, 'ada');
    expect(presses.single.payload, isEmpty);

    Nimvello.actingAs(const AuthUser(id: 2, name: 'Bob'));
    notify.pressAction(
      const LocalNotificationActivation(id: 'ada', actionId: 'other'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(presses, hasLength(1));
  });

  test('the fake refuses a payload a device cannot store', () async {
    final notify = FakeNotificationService();
    final payload = {'at': DateTime(2026)};

    await expectLater(
      notify.showLocal(title: 'T', body: 'B', payload: payload),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
    await expectLater(
      notify.scheduleLocal(
        id: 'a',
        title: 'T',
        body: 'B',
        dateTime: DateTime(2030),
        payload: payload,
      ),
      throwsA(isA<JsonUnsupportedObjectError>()),
    );
  });

  test('a tap the user may not handle leaves the item unread', () async {
    final notify = FakeNotificationService(
      notifications: [_notification('1')],
      canHandle: false,
    );

    await notify.handleTap(notify.notifications.single);

    expect(notify.unreadCount.value, 1);
  });
}

const _config = NimvelloConfig(appName: 'Test', apiBaseUrl: 'http://localhost');

NimvelloNotificationsPlugin _plugin(NotificationService service) =>
    NimvelloNotificationsPlugin(
      service: service,
      config: const NotificationConfig(requestPermissionAfterLogin: false),
    );

Future<void> _testBoot(NotificationService service) => Nimvello.testBoot(
  plugins: [
    NimvelloNotificationsPlugin(
      service: service,
      config: const NotificationConfig(enabled: false),
    ),
  ],
);

Future<void> _boot(
  NotificationService notify, {
  List<NimvelloPlugin> plugins = const [],
}) => Nimvello.boot(
  config: _config,
  storage: FakeStorage(),
  plugins: [_plugin(notify), ...plugins],
  deferStartup: false,
);

AppNotification _notification(String id) => AppNotification(
  id: id,
  type: 't',
  title: 't',
  body: 'b',
  createdAt: DateTime(2026),
);

class _InboxController extends NimvelloController {
  _InboxController(this.notify);

  final NotificationService notify;
}

class _FailingPlugin extends NimvelloPlugin {
  @override
  String get name => 'failing';

  @override
  Future<void> register(NimvelloContext context) async =>
      throw StateError('no');
}
