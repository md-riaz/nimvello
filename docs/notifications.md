# 6 — Notifications

**What you'll do:** Scaffold a complete notification module with one command, wire FCM/APNs for remote push, and build an in-app notification center backed by your API.

---

## Scaffold the module

Run this from your app root to generate the complete notifications module:

```sh
dart run nimvello_cli make:notifications
```

An app from `nimvello new` starts with notifications off. This command, `install:push`, and installing `nimvello_fcm` or `nimvello_local_notifications` turn them on in `lib/main.dart`. If you add an adapter by hand, remove `notifications: NotificationConfig(enabled: false)` yourself.

This writes `lib/app/modules/notifications/` with:

- `NotificationService` — a plain, injected class owning push token registration and the notification list + unread count as `ValueNotifier`s (bind an app-bar badge with `ValueListenableBuilder`)
- `NotificationRepository` and `NotificationRemoteDataSource` — API layer
- `NotificationController`, pages, and widgets
- Noop/mock adapters so everything compiles and runs without Firebase credentials

## The notification stack

```text
Notification UI
  ↓
NotificationController
  ↓
NotificationService (plain injected class, owns ValueNotifier<int> unreadCount)
  ↓
NotificationRepository
  ↓
NotificationRemoteDataSource
  ↓
Nimvello.api
  ↓
Your API
```

Your backend is the notification source of truth — FCM is transport only. The service owns `unreadCount`, the notification list, and push token registration. Never store any of these in a controller.

## Add push support

```sh
# Firebase Cloud Messaging (Android, iOS, Web)
dart run nimvello_cli install:push --fcm

# Local notifications only (no Firebase required)
dart run nimvello_cli install:push --local
```

`install:push --fcm` writes `web/firebase-messaging-sw.js` and `docs/reminders/` with platform-specific checklists for Android, iOS, Web, and Laravel.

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
    POST   /device-tokens           register FCM token
    DELETE /device-tokens/{token}
    ```

    Payload fields: `type`, `title`, `body`, `route`, `data`, `read_at`, timestamps.

## Using `Nimvello.notify`

Once the generated service is bound, interact with it through the facade:

```dart
Nimvello.notify.unreadCount;           // Rx<int> — reactive badge count
Nimvello.notify.notifications;         // RxList<NotificationItem>
await Nimvello.notify.markRead(id);
await Nimvello.notify.markAllRead();
```

## Permission, taps and tokens

When a user is signed in, `Nimvello.boot()` and the login start the adapters, listen for messages and load the notifications. With `NotificationConfig(requestPermissionAfterLogin: false)` this happens without a permission prompt and without registering a device token. Call `Nimvello.notify.requestPermission()` at the moment you want to ask, and again on later starts for a user who agreed: the system does not ask twice, and the token is registered.

A tap on a push or local notification goes to `onNotificationTap` when you pass one to `boot()`, else to the notification's `route`. A tap that arrives before there is a screen, such as the one that launched the app, waits for it.

A notification is marked as read at once, and as unread again when the server does not confirm it.

Adapters of your own can add optional interfaces: `PushTokenRefreshSource` (a replaced device token is registered), `LocalNotificationTapSource` (taps are routed) and `LocalNotificationPermissionRequester` (asks apart from `init()`). Make `onMessage` and `onMessageOpenedApp` readable before `init()`, so that nothing `init()` delivers is lost.

## Rules

- Never call Firebase Messaging or local notification plugins from views or controllers.
- Never store unread counts, notification lists, push tokens, or routing state in controllers.
- Keep the generated noop/mock adapter bound until real platform push is configured.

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
