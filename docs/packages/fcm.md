# nimvello_fcm

**What you'll do:** Install `nimvello_fcm`, complete the Firebase platform setup it can't do for you, wire `NimvelloFcmAdapter` into `Nimvello.boot`, and use `Nimvello.notify` to request permission, read the device token, and react to incoming push messages.

---

## What it does

`nimvello_fcm` is a real [`PushAdapter`](../notifications.md) backed by `firebase_messaging`. Unlike `nimvello_offline`/`nimvello_db`, it does **not** ship a `NimvelloPlugin` — it ships a single adapter class, `NimvelloFcmAdapter`, that you pass to a *named* `Nimvello.boot(...)` argument:

```dart
await Nimvello.boot(
  config: myConfig,
  pushAdapter: NimvelloFcmAdapter(),
);
```

`pushAdapter:` is a top-level `Nimvello.boot()` argument (not nested under `notifications:`) — that's how the framework threads any push provider into the shared `NotificationService`/`NimvelloNotify` without the core package ever depending on Firebase.

The package is intentionally small:

- **`NimvelloFcmAdapter`** — implements `PushAdapter`: `requestPermission()`, `getToken()`, `deleteToken()`, and the `onMessage`/`onMessageOpenedApp` streams, all backed by Firebase Messaging.
- **`FcmClient`** (and its real implementation `FirebaseMessagingClient`) — the injectable seam between the adapter and `firebase_messaging`'s static, platform-channel-backed API. Tests inject a fake `FcmClient`; apps get the real one by default.
- **`pushMessageFromRemoteMessage`** — a pure function mapping a `firebase_messaging` `RemoteMessage` to Nimvello's transport-agnostic `PushMessage`.

## Install

!!! warning "Platform setup is required — it cannot be skipped"
    `nimvello_fcm` needs real Firebase project configuration and a `Firebase.initializeApp()` call before it can be constructed. `nimvello install nimvello_fcm` adds the pub dependency and prints these steps, but it cannot perform Firebase's platform setup or edit `main()` for you — there's no `plugins: [...]` list for this package to be spliced into (see [Plugins →](../plugins.md) for why `pushAdapter:` can't be auto-wired the way `NimvelloOfflinePlugin()`/`NimvelloDbPlugin()` are).

```yaml
dependencies:
  nimvello_fcm:
    path: packages/nimvello_fcm # or the pub.dev version once published
  firebase_core: ^5.1.0
  firebase_messaging: ^17.0.1
```

Or let the CLI add the dependency and print the full checklist:

```bash
nimvello install nimvello_fcm
```

Then, by hand:

1. **Configure Firebase for your app.** Run `flutterfire configure` — it generates `firebase_options.dart` and drops the native config files your platforms need (`google-services.json` for Android, `GoogleService-Info.plist` for iOS).
2. **Initialize Firebase before `Nimvello.boot()`.** `NimvelloFcmAdapter` does not call `Firebase.initializeApp()` itself — the app must do it first:

    ```dart
    import 'package:firebase_core/firebase_core.dart';
    import 'package:nimvello/nimvello.dart';
    import 'package:nimvello_fcm/nimvello_fcm.dart';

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
          notifications: NimvelloNotificationConfig(provider: PushProvider.fcm),
        ),
        pushAdapter: NimvelloFcmAdapter(),
      );

      runApp(const MyApp());
    }
    ```

3. **Set `provider: PushProvider.fcm`** on `NimvelloNotificationConfig` (this is already the default, but make it explicit alongside a real adapter).

Constructing `NimvelloFcmAdapter()` before `Firebase.initializeApp()` has resolved will fail — the ordering above is not optional.

## Usage

Once booted, drive everything through `Nimvello.notify` — never reach for `FirebaseMessaging` directly from app code:

```dart
// Ask the user for permission (also triggered automatically after login if
// NimvelloNotificationConfig.requestPermissionAfterLogin is true, the default).
final granted = await Nimvello.notify.requestPermission();

// Register the device token with your Laravel backend.
await Nimvello.notify.registerDeviceToken();

// React to a message that arrived while the app was foregrounded, or that
// the user tapped to open the app — go through NotificationService's own
// handling (initForUser() wires this up), not FirebaseMessaging streams.
await Nimvello.notify.initForUser();
```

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
  final adapter = NimvelloFcmAdapter(client: FakeFcmClient());
  expect(adapter.provider, 'fcm');
});
```

`pushMessageFromRemoteMessage` is a pure function, so it's testable directly against a `RemoteMessage.fromMap({...})` fixture with no client or Firebase involved at all.

---

**See also:** [Notifications →](../notifications.md) for `NotificationService`/`Nimvello.notify`, [Plugins →](../plugins.md) for why this package wires via `pushAdapter:` instead of `plugins: [...]`, and [nimvello_local_notifications →](local-notifications.md) for the matching local-notification adapter.
