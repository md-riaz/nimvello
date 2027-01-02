# nimvello_fcm

**What you'll do:** Install `nimvello_fcm`, complete the Firebase setup, and use `NimvelloNotifications.notify` to request permission, read the device token, and react to incoming push messages.

---

## What it does

`nimvello_fcm` is a real [`PushAdapter`](../notifications.md) backed by `firebase_messaging`. It is a [plugin](../plugins.md):

```dart
await Nimvello.boot(
  config: myConfig,
  plugins: [NimvelloNotificationsPlugin(), FcmAdapter()],
);
```

[`NimvelloNotificationsPlugin`](notifications.md) uses it as its push adapter, so the core package never depends on Firebase. Installing this package installs `nimvello_notifications` first.

The package is intentionally small:

- **`FcmAdapter`** — the plugin, a `PushAdapter`: `requestPermission()`, `getToken()`, `deleteToken()`, and the `onMessage`/`onMessageOpenedApp` streams, all backed by Firebase Messaging.
- **`FcmClient`** (and its real implementation `FirebaseMessagingClient`) — the injectable seam between the adapter and `firebase_messaging`'s static, platform-channel-backed API. Tests inject a fake `FcmClient`; apps get the real one by default.
- **`pushMessageFromRemoteMessage`** — a pure function mapping a `firebase_messaging` `RemoteMessage` to Nimvello's transport-agnostic `PushMessage`.

## Install

```bash
nimvello install nimvello_fcm
flutter pub add firebase_core
```

The first command adds the dependency and puts `FcmAdapter()` into `plugins: [...]`. The app runs right away, but gets no push messages until Firebase is set up:

1. **Configure Firebase for your app.** Run `flutterfire configure` — it generates `firebase_options.dart` and drops the native config files your platforms need (`google-services.json` for Android, `GoogleService-Info.plist` for iOS).
2. **Initialize Firebase before `Nimvello.boot()`.** `FcmAdapter` does not call `Firebase.initializeApp()` itself — the app must do it first:

    ```dart
    import 'package:firebase_core/firebase_core.dart';
    import 'package:nimvello/nimvello.dart';
    import 'package:nimvello_fcm/nimvello_fcm.dart';
    import 'package:nimvello_notifications/nimvello_notifications.dart';

    import 'firebase_options.dart';

    Future<void> main() async {
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      await Nimvello.boot(
        config: const NimvelloConfig(
          appName: 'My App',
          apiBaseUrl: 'https://api.example.com/api',
        ),
        plugins: [
          NimvelloNotificationsPlugin(
            config: const NotificationConfig(provider: PushProvider.fcm),
          ),
          FcmAdapter(),
        ],
      );

      runApp(const MyApp());
    }
    ```

3. **Set `provider: PushProvider.fcm`** on `NotificationConfig` (this is already the default, but make it explicit alongside a real adapter).

Without `Firebase.initializeApp()`, or on a platform that Firebase Messaging doesn't support, push does not start. `NimvelloNotifications.notify.lastFailure` says why (see [Failures](../notifications.md#failures)), and the rest of the app works.

## Usage

Once booted, drive everything through `NimvelloNotifications.notify` — never reach for `FirebaseMessaging` directly from app code:

```dart
// Ask the user for permission (also triggered automatically after login if
// NotificationConfig.requestPermissionAfterLogin is true, the default). Once
// granted, the device token is registered with your backend.
final granted = await NimvelloNotifications.notify.requestPermission();

// React to a message that arrived while the app was foregrounded, or that
// the user tapped to open the app — go through NotificationService's own
// handling (initForUser() wires this up), not FirebaseMessaging streams.
await NimvelloNotifications.notify.initForUser();
```

A token that Firebase replaces is registered again, as long as the permission is granted. The tap that launched the app is routed once a navigator is on screen.

## Testing without a device

`firebase_messaging`'s API is backed by platform channels that don't exist under `flutter test`. `nimvello_fcm` never talks to `firebase_messaging` directly outside of `FirebaseMessagingClient` — everything else goes through the `FcmClient` seam, so tests inject a fake:

```dart
class FakeFcmClient implements FcmClient {
  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<String?> getToken() async => 'fake-token';

  @override
  Future<void> deleteToken() async {}

  @override
  Stream<RemoteMessage> get onMessage => const Stream.empty();

  @override
  Stream<RemoteMessage> get onMessageOpenedApp => const Stream.empty();
}

test('adapter reports fcm as its provider', () {
  final adapter = FcmAdapter(client: FakeFcmClient());
  expect(adapter.provider, 'fcm');
});
```

`pushMessageFromRemoteMessage` is a pure function, so it's testable directly against a `RemoteMessage.fromMap({...})` fixture with no client or Firebase involved at all.

---

**See also:** [Notifications →](../notifications.md) for `NotificationService`/`NimvelloNotifications.notify`, [Plugins →](../plugins.md) for writing your own adapter, and [nimvello_local_notifications →](local-notifications.md) for the matching local-notification adapter.
