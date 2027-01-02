# nimvello_notifications

Notifications for Nimvello apps: the inbox and unread count, your API's notification endpoints, tap routing, the push and local adapter contracts and their fakes. The Nimvello umbrella does not depend on it, so an app without notifications does not carry it.

## Install

```sh
nimvello install nimvello_notifications
```

This adds the dependency and passes `NimvelloNotificationsPlugin()` to `Nimvello.boot(plugins: [...])`. `nimvello make:notifications`, `install:push` and installing `nimvello_fcm` or `nimvello_local_notifications` install it first.

## Public API

| API | Purpose |
|---|---|
| `NimvelloNotificationsPlugin` | Registers the service; see [the plugin](../notifications.md#the-plugin) |
| `NimvelloNotifications.notify` | The `NotificationService` |
| `NotificationConfig` | Endpoints, routes and startup behaviour |
| `PushAdapter`, `LocalNotificationAdapter` | Implemented by [nimvello_fcm](fcm.md) and [nimvello_local_notifications](local-notifications.md), or your own |
| `package:nimvello_notifications/testing.dart` | `FakeNotificationService`, `FakeNotificationRepository`, `FakeLocalNotificationAdapter` |

It depends on `nimvello_core`, `nimvello_auth`, `nimvello_http` and `get`, not on `nimvello`.

**See also:** [Notifications](../notifications.md) for setup, permissions, taps, failures and testing.
