# Notification Architecture

Nimvello notifications use:

- NotificationService as the single source of truth.
- NotificationRepository for Laravel API access.
- FcmAdapter (package `nimvello_fcm`) for remote push when Firebase is configured.
- LocalNotificationAdapter for local display.
- Without a push adapter, Nimvello uses `NoopPushAdapter`.
- Feature-aware routing and permission-aware display.

Rules:

- Do not store notification state in controllers.
- Do not directly use FirebaseMessaging inside views/controllers.
- Do not directly use FlutterLocalNotificationsPlugin inside views/controllers.
- Use Nimvello.notify when the runtime facade is available, otherwise inject NotificationService from the generated binding.
