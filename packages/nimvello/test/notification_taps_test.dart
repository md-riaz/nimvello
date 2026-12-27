import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  Future<NotificationService> service({
    PushAdapter? push,
    LocalNotificationAdapter? local,
    NotificationRepository? repository,
    NotificationTapHandler? onTap,
    NimvelloNav? nav,
  }) async {
    await Nimvello.testBoot(nav: nav);
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    return NotificationService(
      repository: repository ?? InMemoryNotificationRepository(),
      pushAdapter: push ?? NoopPushAdapter(),
      localAdapter: local ?? InMemoryLocalNotificationAdapter(),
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
    final local = _TapLocalAdapter();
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
    local.taps.add(local.payloads.single);
    await Future<void>.delayed(Duration.zero);

    expect(opened.single.id, '7');
    expect(opened.single.route, '/orders');
    expect(opened.single.data['order'], '3');

    await notify.disposeForUser();
    expect(local.taps.hasListener, isFalse);
  });

  test('a replaced device token is registered', () async {
    final push = _RefreshingPushAdapter();
    final repository = InMemoryNotificationRepository();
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

    await notify.markAsRead('1');
    expect(notify.notifications.single.isUnread, isTrue);
    expect(notify.unreadCount.value, 1);

    await notify.markAllAsRead();
    expect(notify.notifications.single.isUnread, isTrue);
    expect(notify.unreadCount.value, 1);
  });

  test('without the automatic prompt boot still wires the listeners', () async {
    final storage = InMemoryStorage();
    await storage.setToken('token');
    await storage.setJson('velora.auth.user', {'id': 1, 'name': 'Ada'});
    final push = _RecordingPushAdapter();
    final opened = Completer<String>();
    Get.testMode = true; // No widgets for the tap to wait for.

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'http://localhost:1',
        notifications: NotificationConfig(requestPermissionAfterLogin: false),
      ),
      storage: storage,
      pushAdapter: push,
      onNotificationTap: (notification) async =>
          opened.complete(notification.id),
      deferStartup: false,
    );
    push.emitOpenedApp(const PushMessage(id: 'warm'));

    // The tap marks the notification as read first, with a request.
    expect(await opened.future.timeout(const Duration(seconds: 5)), 'warm');
    expect(push.initialized, isTrue);
    expect(push.prompts, 0);

    // The app asks at a moment of its own.
    await Nimvello.notify.requestPermission();
    expect(push.prompts, 1);
    expect(Nimvello.notify.pushToken.value, 'push-token');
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

class _TapLocalAdapter extends InMemoryLocalNotificationAdapter
    implements LocalNotificationTapSource {
  final taps = StreamController<Map<String, dynamic>>.broadcast();

  List<Map<String, dynamic>> get payloads => [
    for (final record in shown) record.payload,
  ];

  @override
  Stream<Map<String, dynamic>> get onTap => taps.stream;
}

class _RefreshingPushAdapter extends NoopPushAdapter
    implements PushTokenRefreshSource {
  _RefreshingPushAdapter() : super(permissionGranted: true, token: 'old-token');

  final tokens = StreamController<String>.broadcast();

  @override
  Stream<String> get onTokenRefresh => tokens.stream;
}

class _FailingReadRepository extends InMemoryNotificationRepository {
  _FailingReadRepository(super.initialItems);

  @override
  Future<void> markAsRead(String id) async => throw StateError('offline');

  @override
  Future<void> markAllAsRead() async => throw StateError('offline');
}
