import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  group('notification models', () {
    test('parses payload and push message data', () {
      final payload = AppNotification.fromJson({
        'notification_id': 'n1',
        'type': 'reminder',
        'title': 'Title',
        'body': 'Body',
        'data': {'item': 7},
        'created_at': '2026-01-02T03:04:05.000Z',
      });

      expect(payload.id, 'n1');
      expect(payload.data, {'item': 7});
      expect(payload.isUnread, isTrue);
      expect(payload.toJson()['created_at'], '2026-01-02T03:04:05.000Z');

      final fromPush = AppNotification.fromPushMessage(
        const PushMessage(
          id: 'm1',
          title: 'Push title',
          data: {'notification_id': 'n2', 'route': '/inbox'},
        ),
      );
      expect(fromPush.id, 'n2');
      expect(fromPush.title, 'Push title');
      expect(fromPush.route, '/inbox');
    });

    test('copies read state and uses default configuration', () {
      final notification = AppNotification(
        id: 'n1',
        type: 'info',
        title: 'Title',
        body: 'Body',
        createdAt: DateTime.utc(2026),
      );
      final read = notification.copyWith(readAt: DateTime.utc(2026, 1, 2));

      expect(read.isRead, isTrue);
      expect(read.id, notification.id);
      expect(const NotificationConfig().enabled, isTrue);
      expect(const NotificationConfig().provider, PushProvider.fcm);
      expect(
        const NotificationEvent(type: NotificationEventType.tapped).data,
        isEmpty,
      );
    });
  });

  test(
    'in-memory local adapter supports scheduling and cancellation',
    () async {
      final adapter = FakeLocalNotificationAdapter();
      await adapter.init();
      await adapter.show(title: 'Title', body: 'Body', payload: {'x': 1});
      await adapter.schedule(
        id: 'schedule-1',
        title: 'Later',
        body: 'Body',
        dateTime: DateTime.utc(2026, 1, 2),
      );

      expect(adapter.initialized, isTrue);
      expect(adapter.shown.single.payload, {'x': 1});
      expect(adapter.scheduled, contains('schedule-1'));
      await adapter.cancel('schedule-1');
      expect(adapter.scheduled, isEmpty);
      await adapter.cancelAll();
      expect(adapter.shown, isEmpty);
    },
  );

  test(
    'in-memory local adapter replaces by id and keeps what was asked',
    () async {
      final adapter = FakeLocalNotificationAdapter();
      await adapter.init();
      await adapter.show(id: 'a', title: 'v1', body: 'b');
      await adapter.show(
        id: 'a',
        title: 'v2',
        body: 'b',
        silent: true,
        actions: const [LocalNotificationAction(id: 'reply', label: 'Reply')],
      );

      expect(adapter.shown.single.title, 'v2');
      expect(adapter.shown.single.silent, isTrue);
      expect(adapter.shown.single.actions.single.id, 'reply');
      await adapter.cancel('a');
      expect(adapter.shown, isEmpty);
      await expectLater(
        adapter.show(title: 't', body: 'b', payload: {'at': DateTime(2026)}),
        throwsA(isA<Error>()),
      );
    },
  );

  test('in-memory activations arrive as on a device', () async {
    final adapter = FakeLocalNotificationAdapter();
    adapter.simulateActivation(const LocalNotificationActivation(id: 'early'));
    adapter.simulateLaunch(const LocalNotificationActivation(id: 'launch'));
    await adapter.init();

    final ids = <String>[];
    final subscription = adapter.activations.listen((a) => ids.add(a.id));
    adapter.simulateActivation(const LocalNotificationActivation(id: 'live'));
    adapter.simulateActivation(const LocalNotificationActivation(id: 'live'));
    await Future<void>.delayed(Duration.zero);

    expect(ids, ['launch', 'live']);
    await subscription.cancel();
  });

  test('noop push adapter can initialize, emit and dispose', () async {
    final adapter = NoopPushAdapter(permissionGranted: true, token: 'token');
    final messages = <PushMessage>[];
    final subscription = adapter.onMessage.listen(messages.add);

    await adapter.init();
    adapter.emitMessage(const PushMessage(id: 'm1'));
    await Future<void>.delayed(Duration.zero);

    expect(adapter.provider, 'none');
    expect(await adapter.requestPermission(), isTrue);
    expect(await adapter.getToken(), 'token');
    expect(messages.single.id, 'm1');

    await adapter.dispose();
    expect(adapter.disposed, isTrue);
    await subscription.cancel();
  });
}
