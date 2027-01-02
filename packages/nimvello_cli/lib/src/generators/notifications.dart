String generateNotificationsPage() =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import '../widgets/notification_badge.dart';

/// The notifications of the signed-in user. `NimvelloNotifications.notify` loads them,
/// marks them as read and opens their route.
class NotificationsPage extends StatefulWidget {
  static const route = '/notifications';

  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() => _report(NimvelloNotifications.notify.fetch);

  /// Tells the user when [action] fails.
  Future<void> _report(Future<void> Function() action) async {
    try {
      await action();
    } on NimvelloFailure catch (failure) {
      Nimvello.feedback.error(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          const NotificationBadge(child: Icon(Icons.notifications)),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: () => _report(NimvelloNotifications.notify.markAllAsRead),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: Obx(() {
          final items = NimvelloNotifications.notify.notifications.toList();
          if (items.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 160),
                Center(child: Text('No notifications yet.')),
              ],
            );
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(
                leading: Icon(
                  item.isRead
                      ? Icons.notifications_none
                      : Icons.notifications_active,
                ),
                title: Text(item.title),
                subtitle: Text(item.body),
                onTap: () => NimvelloNotifications.notify.handleTap(item),
              );
            },
          );
        }),
      ),
    );
  }
}
''';

String generateNotificationBadge() =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

/// [child] with the number of unread notifications on it.
class NotificationBadge extends StatelessWidget {
  final Widget child;

  const NotificationBadge({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final count = NimvelloNotifications.notify.unreadCount.value;
      return Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: child,
      );
    });
  }
}
''';

String generateFirebaseMessagingServiceWorker() => r'''importScripts('https://www.gstatic.com/firebasejs/10.0.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.0.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'YOUR_API_KEY',
  authDomain: 'YOUR_PROJECT.firebaseapp.com',
  projectId: 'YOUR_PROJECT_ID',
  messagingSenderId: 'YOUR_SENDER_ID',
  appId: 'YOUR_APP_ID',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notification = payload.notification || {};
  self.registration.showNotification(notification.title || 'Notification', {
    body: notification.body || '',
    data: payload.data || {},
  });
});
''';

const notificationsAi = '''# Notification Architecture

`NimvelloNotifications.notify` (a `NotificationService`, registered by
`NimvelloNotificationsPlugin` of `nimvello_notifications`) is the single source
of truth: the notification list, the unread count, the push token, and what a
tap opens. Your API is reached through its `NotificationRepository`, with the
endpoints of the `NotificationConfig` of the plugin.

Adapters come from packages: `nimvello_fcm` for push and
`nimvello_local_notifications` for local display. Without them both do nothing.

A class that uses notifications takes a `NotificationService` in its
constructor. Its tests pass a `FakeNotificationService` from
`package:nimvello_notifications/testing.dart`.

Actions such as `fetch` and `markAllAsRead` throw a `NimvelloFailure`: call them
in `run()`. What fails with no caller is in
`NimvelloNotifications.notify.lastFailure`.

Rules:

- Do not store notification state in controllers.
- Do not copy the notification service, repository, or model into the app.
- Do not use FirebaseMessaging or FlutterLocalNotificationsPlugin in views or
  controllers.
''';

String generateAndroidReminder({required bool includeFcm}) =>
    '''# Android Notification Setup Reminder

- Add `android/app/google-services.json` when using FCM.
- Confirm Android Gradle plugin and Google Services plugin setup if FCM is enabled: $includeFcm.
- Add Android 13 notification permission: `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`.
- Create a default notification channel before showing local/foreground notifications.
- Push does nothing until `nimvello_fcm` is installed and Firebase is configured.
''';

String generateIosReminder({required bool includeFcm}) =>
    '''# iOS Notification Setup Reminder

- Add `ios/Runner/GoogleService-Info.plist` when using FCM.
- Enable Push Notifications capability if FCM is enabled: $includeFcm.
- Enable Background Modes -> Remote notifications for remote push.
- Upload APNs key to Firebase Console for FCM delivery.
- Request notification permission after login or at a clear user action.
- Push does nothing until `nimvello_fcm` is installed and APNs/FCM is set up.
''';

String generateWebReminder({required bool includeFcm}) =>
    '''# Web Notification Setup Reminder

- `web/firebase-messaging-sw.js` is generated for FCM installs: $includeFcm.
- Replace placeholder Firebase config values before production use.
- Add Firebase config to `web/index.html` if your app initializes Firebase on web.
- Configure a Web Push certificate / VAPID key in Firebase Console.
- No push arrives without an installed push adapter: Nimvello uses `NoopPushAdapter` then.
''';

String generateLaravelReminder({
  required bool includeFcm,
  required bool includeLocal,
}) =>
    '''# Laravel Notification Setup Reminder

- Laravel remains notification source of truth.
- Provide endpoints for `/notifications`, `/notifications/{id}/read`, `/notifications/read-all`, and `/devices`.
- Store `type`, `feature`, `permission`, `title`, `body`, `route`, `data`, `read_at`, and timestamps.
- Register device tokens only when FCM is enabled: $includeFcm.
- A local-only install does not need FCM server credentials: $includeLocal.
''';
