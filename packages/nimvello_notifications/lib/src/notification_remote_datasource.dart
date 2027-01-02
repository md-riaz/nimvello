import 'package:nimvello_http/nimvello_http.dart';

import 'notification_config.dart';
import 'notification_payload.dart';

class NotificationRemoteDataSource {
  final ApiClient api;
  final NotificationConfig config;

  NotificationRemoteDataSource({required this.api, required this.config});

  Future<List<NotificationPayload>> index() async {
    final response = await api.get<List<NotificationPayload>>(
      config.notificationsEndpoint,
      parser: _parseNotifications,
    );
    return response.data ?? const <NotificationPayload>[];
  }

  Future<void> markAsRead(String id) async {
    await api.post<Object?>(_endpoint(config.markAsReadEndpoint, id));
  }

  Future<void> markAllAsRead() async {
    await api.post<Object?>(config.markAllAsReadEndpoint);
  }

  Future<void> registerDeviceToken({
    required String token,
    required String provider,
    required String platform,
  }) async {
    await api.post<Object?>(
      config.deviceRegisterEndpoint,
      data: {'token': token, 'provider': provider, 'platform': platform},
    );
  }

  Future<void> unregisterDeviceToken({required String token}) async {
    await api.delete<Object?>(
      config.deviceUnregisterEndpoint,
      data: {'token': token},
    );
  }

  // An answer that is no list is a failure, not an empty inbox.
  List<NotificationPayload> _parseNotifications(Object? value) {
    final items = switch (value) {
      null => const <Object?>[],
      List() => value,
      {'data': final List data} => data,
      {'notifications': final List notifications} => notifications,
      _ => throw const FormatException('Not a list of notifications'),
    };

    final parse = config.notificationParser ?? AppNotification.fromJson;
    return items
        .map(
          (item) => item is Map
              ? parse(Map<String, dynamic>.from(item))
              : throw const FormatException('Not a notification'),
        )
        .toList(growable: false);
  }

  String _endpoint(String template, String id) {
    return template.replaceAll('{id}', Uri.encodeComponent(id));
  }
}
