# 6 — Notifications

**What you'll do:** Scaffold a complete notification module with one command, wire FCM/APNs for remote push, and build an in-app notification center backed by your API.

---

## Install

Notifications are a plugin in their own package, [`nimvello_notifications`](packages/notifications.md). An app without it carries no notification code.

```sh
nimvello install nimvello_notifications
```

## Scaffold the module

Run this from your app root to generate the complete notifications module:

```sh
nimvello make:notifications
```

This command, `install:push`, and installing `nimvello_fcm` or `nimvello_local_notifications` install `nimvello_notifications` first when the app lacks it.

This writes `lib/app/modules/notifications/` with:

- `pages/notifications_page.dart`, a list with pull to refresh, "Mark all read", and tap handling
- `widgets/notification_badge.dart`, a badge with the unread count

Add a route for `NotificationsPage.route` to your app router. Neither widget keeps state of its own: the service, repository, and model ship with `nimvello_notifications`. A file that you changed is kept on the next run; pass `--force` to overwrite it.

## The notification stack

```text
NotificationsPage / NotificationBadge
  ↓
NimvelloNotifications.notify (NimvelloNotify, owns the list and unread count)
  ↓
NotificationRepository
  ↓
NotificationRemoteDataSource
  ↓
Nimvello.api
  ↓
Your API
```

Your backend is the notification source of truth — FCM is transport only. Never store the list, the unread count, or the push token in a controller.

## Add push support

```sh
# Firebase Cloud Messaging (Android, iOS, Web)
nimvello install:push --fcm

# Local notifications only (no Firebase required)
nimvello install:push --local
```

`install:push --fcm` writes `web/firebase-messaging-sw.js` and `docs/reminders/` with platform-specific checklists for Android, iOS, Web, and Laravel. The adapters are packages: `nimvello install nimvello_fcm` or `nimvello install nimvello_local_notifications`.

## Platform checklist

=== "Android"
    - Add `android/app/google-services.json`
    - Apply the Google Services Gradle plugin
    - Request `POST_NOTIFICATIONS` permission on Android 13+
    - Set a default notification channel

=== "iOS"
    - Add `ios/Runner/GoogleService-Info.plist`
    - Enable the Push Notifications capability
    - Enable Background Modes → Remote notifications
    - Upload your APNs key to Firebase Console

=== "Web"
    - Configure `web/firebase-messaging-sw.js` with your Firebase project config
    - Add your VAPID key to Firebase Console

=== "Laravel"
    Expose these endpoints:

    ```
    GET    /notifications           paginated list
    POST   /notifications/{id}/read
    POST   /notifications/read-all
    POST   /devices                 register the push token
    DELETE /devices                 remove it, with `token` in the body
    ```

    Payload fields: `type`, `title`, `body`, `route`, `data`, `read_at`, timestamps.

## The plugin

```dart
await Nimvello.boot(
  config: config,
  plugins: [
    NimvelloNotificationsPlugin(
      config: const NotificationConfig(),
      onTap: openNotification,
    ),
    FcmAdapter(),
  ],
);
```

| Parameter | What it does |
|---|---|
| `config` | `NotificationConfig`: endpoints, routes, whether the service starts, whether a login asks for permission |
| `onTap` | Handles a tapped notification, so that the app owns navigation |
| `pushAdapter`, `localAdapter` | An adapter that isn't a plugin. Without one, the first plugin that is a `PushAdapter` or a `LocalNotificationAdapter` is used, wherever it is in the list |
| `service` | Replaces the built-in `NimvelloNotify` |

The plugin starts the service after the first frame, starts it for the user at each sign-in (the sign-in waits for that) and stops it in the logout hook `nimvello.notifications`. A [replaced session](auth.md#a-replaced-session) only makes the service forget the user. While nobody is signed in the startup calls `initLocal`.

## Using `NimvelloNotifications.notify`

`NimvelloNotifications.notify` returns a `NotificationService`:

```dart
NimvelloNotifications.notify.unreadCount;           // Rx<int> — reactive badge count
NimvelloNotifications.notify.notifications;         // RxList<NotificationPayload>
await NimvelloNotifications.notify.markAsRead(id);
await NimvelloNotifications.notify.markAllAsRead();
```

A class that uses notifications takes a `NotificationService` in its constructor, and its module factory passes `NimvelloNotifications.notify`.

`NimvelloNotificationsPlugin(service: ...)` replaces the service with one of your own. It brings its own adapters, server calls and tap routing, so `onTap`, `pushAdapter`, `localAdapter` and adapter plugins don't reach it. The plugin calls its `initForUser`, `initLocal`, `disposeForUser`, `forgetUser` and `abandon` (`Nimvello.reset()` and a failed boot call `abandon`).

## Testing

`FakeNotificationService` from `package:nimvello_notifications/testing.dart` keeps the notifications in memory and records what the app asked for; `pressAction` presses a button of a local notification. It needs no adapter, server or widget:

```dart
final notify = FakeNotificationService(
  notifications: [
    AppNotification(
      id: '1',
      type: 'system',
      title: 'Welcome',
      body: 'Hello',
      createdAt: DateTime(2026),
    ),
  ],
);
await Nimvello.testBoot(
  plugins: [NimvelloNotificationsPlugin(service: notify)],
);

await NimvelloNotifications.notify.markAllAsRead();

expect(notify.unreadCount.value, 0);
```

Set `notify.failure` to a `NimvelloFailure` to test how a screen handles one: the actions then throw it.

The plugin starts the service at startup and at a login only when `NotificationConfig.enabled` is true, which it is by default. Pass `config: NotificationConfig(enabled: false)` to keep a test from starting it.

## Permission, taps and tokens

When a user is signed in, the login, and the plugin after the first frame, start the adapters, listen for messages and load the notifications. `Nimvello.ready` completes when that start is done. With `NotificationConfig(requestPermissionAfterLogin: false)` this happens without a permission prompt and without registering a device token. Call `NimvelloNotifications.notify.requestPermission()` at the moment you want to ask, and again on later starts for a user who agreed: the system does not ask twice, and the token is registered.

A tap on a push or local notification goes to `onTap` when you pass one to the plugin, else to the notification's `route`. A tap that arrives before there is a screen, such as the one that launched the app, waits for it.

`showLocal` also takes an `id` that replaces a shown notification, `actions` and `silent`. Presses of actions arrive in `NimvelloNotifications.notify.localActions`. A local notification belongs to the user who showed it: see [Which user gets it](packages/local-notifications.md#which-user-gets-it).

A notification is marked as read at once, and as unread again when the server does not confirm it.

## Failures

An action that the app calls (`fetch`, `markAsRead`, `markAllAsRead`, `registerDeviceToken`, `requestPermission`, `showLocal`, `scheduleLocal`, `cancelLocal`, `cancelAllLocal`) throws a [`NimvelloFailure`](packages/core.md#failures-and-results) when it fails, so run it like any other work:

```dart
await run(NimvelloNotifications.notify.markAllAsRead);
```

`requestPermission` answering `false` is not a failure: the permission was refused. A `payload` that cannot be stored as JSON is a bug and throws the `Error` as it is.

`initForUser`, `initLocal` and `disposeForUser` go on instead of throwing. What fails there, and in the work that messages, taps and new device tokens start, is in `NimvelloNotifications.notify.lastFailure`, a `NotificationFailure` with the `NotificationOperation` and the `NimvelloFailure`:

```dart
ever(NimvelloNotifications.notify.lastFailure, (NotificationFailure? problem) {
  if (problem == null) return;
  log('${problem.operation.name}: ${problem.failure.cause}');
});
```

The plugin starts the notifications after the first frame, so read `lastFailure.value` too when you subscribe late. It is cleared at logout.

A `service:` replacement that throws from `initForUser` or `disposeForUser` does not stop the login or logout; the error goes to `FlutterError.onError`.

Adapters of your own can add optional interfaces: `PushTokenRefreshSource` (a replaced device token is registered), `LocalNotificationActivationSource` (taps are routed and actions reach `localActions`) and `LocalNotificationPermissionRequester` (asks apart from `init()`). Make `onMessage` and `onMessageOpenedApp` readable before `init()`, so that nothing `init()` delivers is lost.

## Rules

- Never call Firebase Messaging or local notification plugins from views or controllers.
- Never store unread counts, notification lists, push tokens, or routing state in controllers.
- Without an adapter package, push and local notifications do nothing.

## Android foreground services

Android 12 (API 31)+ restricts starting a foreground service while the app is
in the background. Wrap the platform start callback so the restriction is
reported as a value and can be handled without crashing:

```dart
final result = await const AndroidForegroundServiceGuard().start(
  () => platform.startForegroundService(),
);
switch (result) {
  case AndroidForegroundStarted(): break;
  case AndroidBackgroundStartBlocked(): // defer until user-visible
  case AndroidForegroundStartFailed(:final error): // report failure
}
```

The guard recognizes `ForegroundServiceStartNotAllowedException` and the
equivalent platform-channel exception; other errors are returned as
`AndroidForegroundStartFailed`.

For ongoing notifications, use `AndroidOngoingNotification` as the
configuration alongside your foreground service notification. Set Android's
`onlyAlertOnce: true` so updates do not repeatedly alert. Android 14+ permits
users to dismiss some ongoing notifications; pass `onDismissed` to repost when
the service must remain visible. Provide an explicit action such as
`exitActionId: 'stop_service'` and stop the service when that action is
activated (`handlesExit(activation.actionId)`). Dismissing and stopping are
separate operations.

Declare the service type and permissions required by Android 14/API 34. For a
phone-call service, `MANAGE_OWN_CALLS` is also a prerequisite for the
`phoneCall` type (and the app must meet Android's role/eligibility rules):

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_PHONE_CALL" />
<uses-permission android:name="android.permission.MANAGE_OWN_CALLS" />
<application>
  <service android:name=".MyCallService"
      android:foregroundServiceType="phoneCall" />
</application>
```

`AndroidForegroundServiceType.phoneCall` exposes the manifest type and
additional permissions. Android 15 further enforces foreground-service type
and permission declarations; declare only types the service actually uses.

---

**Next:** [7 — Scaffold a Module →](scaffolding.md)
