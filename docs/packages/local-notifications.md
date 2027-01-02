# nimvello_local_notifications

**What you'll do:** Install `nimvello_local_notifications`, show, schedule and cancel on-device notifications through `NimvelloNotifications.notify`, receive taps and action presses, and test all of it without a device.

---

## What it does

`nimvello_local_notifications` implements [`LocalNotificationAdapter`](../notifications.md), the one local notification contract, with `flutter_local_notifications`. It is a [plugin](../plugins.md):

```dart
await Nimvello.boot(
  config: myConfig,
  plugins: [NimvelloNotificationsPlugin(), LocalNotificationsAdapter()],
);
```

[`NimvelloNotificationsPlugin`](notifications.md) uses it as its local adapter; installing this package installs `nimvello_notifications` first. Without an adapter, the plugin falls back to `NoopLocalNotificationAdapter`, which shows nothing and reports no tap.

The package is intentionally small:

- **`LocalNotificationsAdapter`** — implements `LocalNotificationAdapter`, `LocalNotificationActivationSource` and `LocalNotificationPermissionRequester`. `flutter_local_notifications` needs integer ids, so the adapter derives one from your string id with a stable 32-bit hash: the same id replaces the notification, and `cancel` works after an app restart. The string id travels in the payload under the key `nimvello_id`.
- **`LocalNotificationsClient`** (and its real implementation `FlutterLocalNotificationsClient`) — the injectable seam between the adapter and the plugin, with everything plugin-specific (Android notification channel, Darwin settings, Windows toasts, timezone conversion). A client that can tell the tap that launched the app also implements `LocalNotificationsStartupClient`.

The models (`LocalNotificationAction`, `LocalNotificationActivation`, `LocalNotificationRecord`) are in `nimvello_notifications`.

## Install

```bash
nimvello install nimvello_local_notifications
```

This adds the dependency and puts `LocalNotificationsAdapter()` into `plugins: [...]`.

### Android

No manual channel setup is needed — `FlutterLocalNotificationsClient.initialize()` (called by `LocalNotificationsAdapter.init()`, which `NotificationService.initForUser()` calls for you) creates the notification channel (`velora_default_channel` by default) on first use. Make sure your app has a launcher icon at the default path (`@mipmap/ic_launcher`) or pass a custom `androidDefaultIcon` when constructing `FlutterLocalNotificationsClient` yourself.

### Permission

`initialize()` never prompts. `LocalNotificationsAdapter.requestPermission()` does, on Android 13+, iOS and macOS. `NimvelloNotifications.notify` calls it after login when `NotificationConfig.requestPermissionAfterLogin` is true, and from `NimvelloNotifications.notify.requestPermission()`. An app that uses `FlutterLocalNotificationsClient` directly calls `requestPermission()` on it.

## Usage

Drive local notifications through `NimvelloNotifications.notify` — never call `FlutterLocalNotificationsPlugin` directly from app code:

```dart
// Immediate notification.
await NimvelloNotifications.notify.showLocal(
  title: 'Upload complete',
  body: 'Your file finished processing.',
);

// With your own id (the same id replaces it), buttons and no sound.
await NimvelloNotifications.notify.showLocal(
  id: 'msg-42',
  title: 'New message',
  body: 'Hello there',
  payload: {'route': '/threads/7'},
  silent: true,
  actions: const [
    LocalNotificationAction(id: 'open', label: 'Open'),
    LocalNotificationAction(
      id: 'reply',
      label: 'Reply',
      textInputPlaceholder: 'Type a reply...',
    ),
  ],
);

// Scheduled notification, keyed by your own string id.
await NimvelloNotifications.notify.scheduleLocal(
  id: 'daily_reminder',
  title: 'Reminder',
  body: 'Submit your timesheet',
  dateTime: DateTime.now().add(const Duration(hours: 8)),
);

// Cancel one notification, shown or scheduled, or everything.
await NimvelloNotifications.notify.cancelLocal('daily_reminder');
await NimvelloNotifications.notify.cancelAllLocal();
```

## Taps and actions

A **tap on the notification**, also one that launched the app, routes through `NotificationService.handleTap` like a tap on a push: the payload's `route`, `feature` and `permission` apply, and `notification_id` is marked as read. The local copy of a foreground push message carries these keys.

`notification.data` is the payload, or its `data` map when it has one, as for a push. The notification's string id is added as `local_notification_id`, and what the platform reports on top, if anything, as `local_notification_data`.

A **press of an action** arrives in `NimvelloNotifications.notify.localActions`:

```dart
_subscription = NimvelloNotifications.notify.localActions.listen((activation) {
  if (activation.actionId == 'reply') {
    send(activation.payload['route'], activation.input);
  }
});
```

A `LocalNotificationActivation` has the notification's string `id`, the `actionId`, the typed `input`, the `payload` and the platform's `data`. A press waits for the first listener, so subscribe when your screen or session service starts. A platform that reports the launch tap twice delivers it once: the same notification and action are reported once within two seconds.

### Which user gets it

`showLocal` and `scheduleLocal` put the signed-in user's id into the payload (key `nimvello_user`). It is removed again before your code sees the payload.

| Notification shown | Tap | Action press |
|---|---|---|
| By the signed-in user | Routes | Delivered |
| By another user | Dropped | Dropped |
| While signed out, or by an earlier version | Routes | Delivered only while signed out |

The user is the one signed in when the tap or press is delivered, also when it waited for a listener. A tap on a user's notification while nobody is signed in waits for the next login, and routes only if it is theirs.

The notifications plugin calls `init()` also while nobody is signed in, when `NotificationConfig.enabled` is true, so guests and apps without a sign-in get taps and presses. Without a user, `handleTap` routes to `unauthenticatedRoute`: pass `onTap` to `NimvelloNotificationsPlugin` to route elsewhere.

A logout forgets presses that nobody has heard. A user whose model has no id (see `AuthConfig.userIdExtractor`) gets no action presses. A logout does not remove shown or scheduled notifications, so their text stays visible: call `cancelAllLocal()` when it is private.

### Platforms

- **Action buttons** are shown on Windows. Android, iOS, macOS and Linux show the notification without them.
- **Windows** reports the text of an input in `activation.data`, keyed by the action id, not in `input`. A toast holds about 5 KB, and each button carries the payload, so keep it small. `FlutterLocalNotificationsClient` takes `windowsAppName`, `windowsAppUserModelId`, `windowsGuid` and `windowsIconPath`.
- **Linux** has no scheduler, so `schedule` throws there. A tap that starts the app isn't reported.

For Android device verification, have a background worker post a local notification, terminate the app process through normal Android process termination (do not force-stop it), then tap the notification and confirm the app opens its target once.

### Exact vs. inexact scheduling (Android)

`FlutterLocalNotificationsClient` schedules with `AndroidScheduleMode.inexactAllowWhileIdle` by default -- it needs no special permission and never throws a `SecurityException` on Android 12+/14+. If you need exact-time delivery, pass `androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle` explicitly when constructing the client, and make sure your app declares/requests the `SCHEDULE_EXACT_ALARM` permission (Android 12+ requires declaring it; Android 14+ also requires the user to grant it via Settings). Most reminder-style notifications are fine a few seconds/minutes off and should stick with the (safe) default:

```dart
plugins: [
  LocalNotificationsAdapter(
    client: FlutterLocalNotificationsClient(
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle, // only if you truly need exact timing
    ),
  ),
],
```

## Testing without a device

An app test uses `FakeNotificationService` (see [Testing notifications](../notifications.md#testing)):

```dart
final notify = FakeNotificationService();
await Nimvello.testBoot(
  plugins: [NimvelloNotificationsPlugin(service: notify)],
);
await notify.initForUser();

await notify.showLocal(id: 'msg-42', title: 'New message', body: 'Hello');
notify.pressAction(
  const LocalNotificationActivation(id: 'msg-42', actionId: 'reply'),
);
```

The fake applies the rules of [Which user gets it](#which-user-gets-it): a press reaches the user who showed the notification.

To test the real service, or a class that takes the adapter, use `FakeLocalNotificationAdapter` from `package:nimvello_notifications/testing.dart` (or `package:nimvello/testing.dart`). It records `shown` and `scheduled`, and reports `simulateActivation` (a tap while the app runs) and `simulateLaunch` (the tap that started it).

`flutter_local_notifications` talks to platform channels that don't exist under `flutter test`. To test `LocalNotificationsAdapter` itself, pass it a `LocalNotificationsClient` of your own.

---

**See also:** [Notifications →](../notifications.md) for `NotificationService`/`NimvelloNotifications.notify`, [Plugins →](../plugins.md) for writing your own adapter, [nimvello_fcm →](fcm.md) for the matching remote-push adapter, and [nimvello_desktop →](desktop.md) for forwarding activations to the desktop coordinator.
