import 'package:nimvello_notifications/nimvello_notifications.dart';

import 'notification_repository.dart';

/// A [NotificationRepository] without a server, for tests. It keeps [items] in
/// memory and records the device tokens it is given.
class FakeNotificationRepository implements NotificationRepository {
  final List<NotificationPayload> items;
  final List<Map<String, String>> registeredTokens = <Map<String, String>>[];
  final List<String> unregisteredTokens = <String>[];

  FakeNotificationRepository([List<NotificationPayload>? initialItems])
    : items = List<NotificationPayload>.from(
        initialItems ?? const <NotificationPayload>[],
      );

  @override
  Future<List<NotificationPayload>> index() async =>
      List<NotificationPayload>.from(items);

  @override
  Future<void> markAsRead(String id) async {
    final index = items.indexWhere((item) => item.id == id);
    if (index != -1) {
      items[index] = items[index].copyWith(readAt: DateTime.now());
    }
  }

  @override
  Future<void> markAllAsRead() async {
    final now = DateTime.now();
    for (var index = 0; index < items.length; index += 1) {
      items[index] = items[index].copyWith(readAt: now);
    }
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String provider,
    required String platform,
  }) async {
    registeredTokens.add({
      'token': token,
      'provider': provider,
      'platform': platform,
    });
  }

  @override
  Future<void> unregisterDeviceToken({required String token}) async {
    unregisteredTokens.add(token);
  }
}
