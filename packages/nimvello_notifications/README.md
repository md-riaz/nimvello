# nimvello_notifications

Notifications for Nimvello apps: the service, the server calls, the adapter contracts and the plugin. The Nimvello umbrella does not depend on it, so an app without notifications does not carry it.

```sh
nimvello install nimvello_notifications
```

```dart
await Nimvello.boot(
  config: config,
  plugins: [NimvelloNotificationsPlugin()],
);

await NimvelloNotifications.notify.fetch();
```

Import `package:nimvello_notifications/nimvello_notifications.dart` for the public API. Tests import `FakeNotificationService`, `FakeNotificationRepository` and `FakeLocalNotificationAdapter` from `package:nimvello_notifications/testing.dart`. See [notifications](../../docs/notifications.md).
