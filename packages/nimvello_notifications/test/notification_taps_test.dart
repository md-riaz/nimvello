import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  Future<NimvelloNotify> service({
    PushAdapter? push,
    LocalNotificationAdapter? local,
    NotificationRepository? repository,
    NotificationTapHandler? onTap,
    NimvelloNav? nav,
  }) async {
    await Nimvello.testBoot(nav: nav);
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    return NimvelloNotify(
      repository: repository ?? FakeNotificationRepository(),
      pushAdapter: push ?? NoopPushAdapter(),
      localAdapter: local ?? FakeLocalNotificationAdapter(),
      auth: Nimvello.auth,
      feature: Nimvello.feature,
      permission: Nimvello.permission,
      nav: Nimvello.nav,
      config: const NotificationConfig(),
      onNotificationTap: onTap,
    );
  }

  test(
    'the tap that launched the app arrives during the adapter init',
    () async {
      final opened = <String>[];
      final notify = await service(
        push: _ColdStartPushAdapter(),
        onTap: (notification) async => opened.add(notification.id),
      );

      await notify.initForUser();
      await Future<void>.delayed(Duration.zero);

      expect(opened, ['cold']);
    },
  );

  testWidgets('a tap before there is a navigator routes once there is one', (
    tester,
  ) async {
    final notify = await service();
    Get.testMode = false;

    await notify.handleTap(_notification('1', route: '/orders'));
    await tester.pumpWidget(
      GetMaterialApp(
        getPages: [
          GetPage(name: '/', page: () => const Text('home')),
          GetPage(name: '/orders', page: () => const Text('orders')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('orders'), findsOneWidget);
  });

  testWidgets('a tap waits until the navigation of the app is ready', (
    tester,
  ) async {
    // A router of its own: nothing is ever mounted on `Get.key`.
    final nav = FakeNav()..isReady = false;
    final notify = await service(nav: nav);
    Get.testMode = false;

    await notify.handleTap(_notification('1', route: '/orders'));
    await tester.pumpWidget(const SizedBox());
    expect(nav.calls, isEmpty);

    nav.isReady = true;
    await tester.pumpWidget(const Placeholder());

    expect(nav.calls, const [NavCall.to('/orders')]);
  });

  test('a tap on a shown local notification routes like the push', () async {
    final push = NoopPushAdapter();
    final local = FakeLocalNotificationAdapter();
    final opened = <NotificationPayload>[];
    final notify = await service(
      push: push,
      local: local,
      onTap: (notification) async => opened.add(notification),
    );
    await notify.initForUser();

    push.emitMessage(
      const PushMessage(
        id: '7',
        title: 'Title',
        data: {
          'route': '/orders',
          'data': {'order': '3'},
        },
      ),
    );
    await Future<void>.delayed(Duration.zero);
    local.tap(local.shown.single);
    await Future<void>.delayed(Duration.zero);

    expect(opened.single.id, '7');
    expect(opened.single.route, '/orders');
    expect(opened.single.data['order'], '3');

    await notify.disposeForUser();
    Nimvello.auth.currentUser.value = null;
    Nimvello.auth.state.value = SessionState.guest;
    local.tap(local.shown.single, id: 'again');
    await Future<void>.delayed(Duration.zero);
    expect(opened, hasLength(1));
  });

  group('local notifications and the session', () {
    late FakeLocalNotificationAdapter local;
    late List<NotificationPayload> opened;
    late List<LocalNotificationActivation> actions;
    late NimvelloNotify notify;

    setUp(() async {
      local = FakeLocalNotificationAdapter();
      opened = [];
      actions = [];
      notify = await service(
        local: local,
        onTap: (notification) async => opened.add(notification),
      );
      await notify.initForUser();
    });

    void listen() {
      final subscription = notify.localActions.listen(actions.add);
      addTearDown(subscription.cancel);
    }

    Future<void> delivered() => Future<void>.delayed(Duration.zero);

    /// Shows a notification as the signed-in user, or as nobody.
    Future<LocalNotificationRecord> show(String id) async {
      await notify.showLocal(
        id: id,
        title: 'Title',
        body: 'Body',
        payload: {'route': '/orders'},
        actions: const [LocalNotificationAction(id: 'approve', label: 'OK')],
      );
      return local.shown.last;
    }

    Future<void> switchTo(AuthUser? user) async {
      await notify.disposeForUser();
      if (user == null) {
        Nimvello.auth.currentUser.value = null;
        Nimvello.auth.state.value = SessionState.guest;
      } else {
        Nimvello.actingAs(user);
        await notify.initForUser();
      }
    }

    test('an action and a tap of the user arrive without the owner', () async {
      final record = await show('a');
      expect(record.payload['nimvello_user'], '1');
      expect(record.actions.single.id, 'approve');
      listen();

      local.tap(record, actionId: 'approve', input: 'yes');
      local.tap(record);
      await delivered();

      expect(actions.single.id, 'a');
      expect(actions.single.input, 'yes');
      expect(actions.single.payload, {'route': '/orders'});
      expect(opened.single.route, '/orders');
      expect(opened.single.data, {
        'route': '/orders',
        'local_notification_id': 'a',
      });
    });

    test('a press waiting when another user signs in is dropped', () async {
      final record = await show('a');
      local.tap(record, actionId: 'approve');
      await delivered();
      // A login over a live session runs no logout.
      Nimvello.actingAs(const AuthUser(id: 2, name: 'Bob'));

      listen();
      await delivered();

      expect(actions, isEmpty);
    });

    test('a tap while signed out waits for the login of its user', () async {
      final record = await show('a');
      await switchTo(null);
      local.tap(record);
      await delivered();
      expect(opened, isEmpty);

      Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
      await notify.initForUser();
      await delivered();

      expect(opened.single.data['local_notification_id'], 'a');
    });

    test('a tap while signed out is not given to another user', () async {
      final record = await show('a');
      await switchTo(null);
      local.tap(record);
      await delivered();

      await switchTo(const AuthUser(id: 2, name: 'Bob'));
      await delivered();

      expect(opened, isEmpty);
    });

    test('a scheduled notification belongs to its user too', () async {
      await notify.scheduleLocal(
        id: 'later',
        title: 'T',
        body: 'B',
        dateTime: DateTime(2030),
      );
      expect(local.scheduled['later']!.payload['nimvello_user'], '1');
    });

    test('another user gets neither its action nor its tap', () async {
      final record = await show('a');
      await switchTo(const AuthUser(id: 2, name: 'Bob'));
      listen();

      local.tap(record, actionId: 'approve');
      local.tap(record);
      await delivered();

      expect(actions, isEmpty);
      expect(opened, isEmpty);
    });

    test('the launch activation of another user is dropped at login', () async {
      final record = await show('a');
      await switchTo(null);
      local.simulateLaunch(_activation(record, actionId: 'approve'));

      Nimvello.actingAs(const AuthUser(id: 2, name: 'Bob'));
      await notify.initForUser();
      listen();
      await delivered();

      expect(actions, isEmpty);
    });

    test('the launch activation waits for its user and a listener', () async {
      final record = await show('a');
      await switchTo(null);
      local.simulateLaunch(_activation(record, actionId: 'approve'));

      Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
      await notify.initForUser();
      await delivered();
      listen();
      await delivered();

      expect(actions.single.actionId, 'approve');
    });

    test('a logout forgets an action nobody has heard', () async {
      final record = await show('a');
      local.tap(record, actionId: 'approve');
      await delivered();
      await switchTo(const AuthUser(id: 2, name: 'Bob'));

      listen();
      await delivered();

      expect(actions, isEmpty);
    });

    test('a notification shown signed out acts only signed out', () async {
      await switchTo(null);
      final record = await show('a');
      expect(record.payload, isNot(contains('nimvello_user')));

      Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
      await notify.initForUser();
      listen();
      local.tap(record, actionId: 'approve');
      // Its tap still navigates, as one of an earlier version does.
      local.tap(record);
      await delivered();
      expect(actions, isEmpty);
      expect(opened.single.route, '/orders');

      await switchTo(null);
      await notify.initForUser();
      // Another id: the adapter reports a repeated press once.
      local.tap(record, id: 'b', actionId: 'approve');
      await delivered();
      expect(actions.single.actionId, 'approve');
    });

    test('a user without an id gets no action', () async {
      await switchTo(const AuthUser(id: 0, name: 'No id'));
      final record = await show('a');
      listen();

      local.tap(record, actionId: 'approve');
      await delivered();

      expect(actions, isEmpty);
    });
  });

  test('boot hears local notifications while signed out', () async {
    final local = FakeLocalNotificationAdapter();
    final opened = <NotificationPayload>[];
    final actions = <LocalNotificationActivation>[];
    local.simulateLaunch(
      const LocalNotificationActivation(id: 'cold', actionId: 'open'),
    );
    Get.testMode = true;

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'http://localhost:1',
      ),
      storage: FakeStorage(),
      plugins: [
        NimvelloNotificationsPlugin(
          localAdapter: local,
          onTap: (notification) async => opened.add(notification),
        ),
      ],
      deferStartup: false,
    );
    final subscription = NimvelloNotifications.notify.localActions.listen(
      actions.add,
    );
    addTearDown(subscription.cancel);
    await NimvelloNotifications.notify.showLocal(
      id: 'a',
      title: 'T',
      body: 'B',
    );
    local.tap(local.shown.single);
    await Future<void>.delayed(Duration.zero);

    expect(Nimvello.auth.check, isFalse);
    expect(actions.single.id, 'cold');
    expect(opened.single.data['local_notification_id'], 'a');
  });

  test('a replaced device token is registered', () async {
    final push = _RefreshingPushAdapter();
    final repository = FakeNotificationRepository();
    final notify = await service(push: push, repository: repository);
    await notify.initForUser();

    push.tokens.add('new-token');
    await Future<void>.delayed(Duration.zero);

    expect(notify.pushToken.value, 'new-token');
    expect(repository.registeredTokens.last['token'], 'new-token');

    await notify.disposeForUser();
    expect(push.tokens.hasListener, isFalse);
  });

  test('a failed markAsRead leaves the notification unread', () async {
    final notify = await service(
      repository: _FailingReadRepository([_notification('1')]),
    );
    await notify.fetch();

    await expectLater(notify.markAsRead('1'), throwsA(isA<NetworkFailure>()));
    expect(notify.notifications.single.isUnread, isTrue);
    expect(notify.unreadCount.value, 1);

    await expectLater(notify.markAllAsRead(), throwsA(isA<NetworkFailure>()));
    expect(notify.notifications.single.isUnread, isTrue);
    expect(notify.unreadCount.value, 1);
  });

  test('without the automatic prompt boot still wires the listeners', () async {
    final storage = FakeStorage();
    await storage.setToken('token');
    await storage.setJson('velora.auth.user', {'id': 1, 'name': 'Ada'});
    final push = _RecordingPushAdapter();
    final opened = Completer<String>();
    Get.testMode = true; // No widgets for the tap to wait for.

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'http://localhost:1',
      ),
      storage: storage,
      plugins: [
        NimvelloNotificationsPlugin(
          config: const NotificationConfig(requestPermissionAfterLogin: false),
          pushAdapter: push,
          onTap: (notification) async => opened.complete(notification.id),
        ),
      ],
      deferStartup: false,
    );
    push.emitOpenedApp(const PushMessage(id: 'warm'));

    // The tap marks the notification as read first, with a request.
    expect(await opened.future.timeout(const Duration(seconds: 5)), 'warm');
    expect(push.initialized, isTrue);
    expect(push.prompts, 0);

    // The app asks at a moment of its own.
    await NimvelloNotifications.notify.requestPermission();
    expect(push.prompts, 1);
    expect(NimvelloNotifications.notify.pushToken.value, 'push-token');
  });
}

AppNotification _notification(String id, {String? route}) => AppNotification(
  id: id,
  type: 'test',
  title: 'Title',
  body: 'Body',
  route: route,
  createdAt: DateTime(2026),
);

/// Delivers the launch tap from init(), as FcmAdapter does.
class _ColdStartPushAdapter extends NoopPushAdapter {
  @override
  Future<void> init() async => emitOpenedApp(const PushMessage(id: 'cold'));
}

class _RecordingPushAdapter extends NoopPushAdapter {
  _RecordingPushAdapter() : super(permissionGranted: true, token: 'push-token');

  int prompts = 0;

  @override
  Future<bool> requestPermission() {
    prompts++;
    return super.requestPermission();
  }
}

LocalNotificationActivation _activation(
  LocalNotificationRecord record, {
  String? id,
  String? actionId,
  String? input,
}) => LocalNotificationActivation(
  id: id ?? record.id,
  actionId: actionId,
  input: input,
  payload: record.payload,
);

extension on FakeLocalNotificationAdapter {
  /// Taps [record], or one of its actions.
  void tap(
    LocalNotificationRecord record, {
    String? id,
    String? actionId,
    String? input,
  }) => simulateActivation(
    _activation(record, id: id, actionId: actionId, input: input),
  );
}

class _RefreshingPushAdapter extends NoopPushAdapter
    implements PushTokenRefreshSource {
  _RefreshingPushAdapter() : super(permissionGranted: true, token: 'old-token');

  final tokens = StreamController<String>.broadcast();

  @override
  Stream<String> get onTokenRefresh => tokens.stream;
}

class _FailingReadRepository extends FakeNotificationRepository {
  _FailingReadRepository(super.initialItems);

  @override
  Future<void> markAsRead(String id) async =>
      throw const NetworkFailure('offline');

  @override
  Future<void> markAllAsRead() async => throw const NetworkFailure('offline');
}
