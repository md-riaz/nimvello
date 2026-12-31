import 'notification_remote_datasource.dart';

import 'package:nimvello_notifications/nimvello_notifications.dart';

abstract class NotificationRepository {
  Future<List<NotificationPayload>> index();

  Future<void> markAsRead(String id);

  Future<void> markAllAsRead();

  Future<void> registerDeviceToken({
    required String token,
    required String provider,
    required String platform,
  });

  Future<void> unregisterDeviceToken({required String token});
}

class NotificationRepositoryImpl implements NotificationRepository {
  final NotificationRemoteDataSource remote;

  NotificationRepositoryImpl(this.remote);

  @override
  Future<List<NotificationPayload>> index() => remote.index();

  @override
  Future<void> markAsRead(String id) => remote.markAsRead(id);

  @override
  Future<void> markAllAsRead() => remote.markAllAsRead();

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String provider,
    required String platform,
  }) {
    return remote.registerDeviceToken(
      token: token,
      provider: provider,
      platform: platform,
    );
  }

  @override
  Future<void> unregisterDeviceToken({required String token}) {
    return remote.unregisterDeviceToken(token: token);
  }
}
