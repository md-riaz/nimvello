# Plugins

**What you'll do:** Understand Nimvello's modular ecosystem model, author a `NimvelloPlugin`, and register it via `Nimvello.boot(plugins: [...])`.

---

## The model: lean core, official packages

Nimvello's core (`package:nimvello`) stays deliberately small — auth, API client, permissions, storage, routing. Everything else is meant to ship as its own package: `nimvello_offline`, `nimvello_db`, `nimvello_analytics`, `nimvello_chat`, or whatever your app needs — installed from `pub.dev` and wired in at boot, the same way a Laravel app pulls in a Composer package and publishes its service provider.

You've already seen this philosophy in a few places:

- **`PushAdapter`** — swap in `FcmAdapter` or your own provider without touching `NotificationService`.
- **`UploadAdapter`** — plug in S3, Cloudinary, or a local disk adapter for media uploads.
- **`ApiInterceptor`** — add logging, retries, or auth refresh to the shared Dio client.

`NimvelloPlugin` generalizes this: instead of one extension point per subsystem, a plugin gets a single hook — `register(NimvelloContext)` — that runs after all core services are wired, and from there can register its own services, add interceptors, and hook into logout, all through one typed surface.

## Authoring a plugin

Implement `NimvelloPlugin`:

```dart
import 'package:nimvello/nimvello.dart';

class UploadsPlugin extends NimvelloPlugin {
  const UploadsPlugin();

  @override
  String get name => 'uploads';

  @override
  Future<void> register(NimvelloContext context) async {
    final uploads = UploadService();
    context.put<UploadService>(uploads);

    // See every request of the shared API client.
    context.addInterceptor(UploadInterceptor(uploads));

    // Flush any pending user-scoped state on logout.
    context.onBeforeLogout(name, () async {
      await uploads.clear();
    });
  }
}
```

## `NimvelloContext` API

`register` receives a `NimvelloContext`, the only surface a plugin needs. While plugins register, GetX holds none of the framework's services or the plugins' and `Nimvello.*` throws, so resolve and publish through the context, not with `Get.find` or `Get.put`:

| Method | Purpose |
|---|---|
| `context.config` | The `NimvelloConfig` passed to `boot()`. |
| `context.put<T>(dependency)` | Register a permanent singleton. Once `boot()` returns, app code resolves it with `Get.find<T>()` or your own facade getter. |
| `context.find<T>()` / `context.isRegistered<T>()` | Resolve or probe for a dependency (yours, an earlier plugin's or core's). |
| `context.lazyPut<T>(builder)` | Register a singleton that is created when it is first resolved. |
| `context.onDispose(dispose)` | Close what the plugin opened, when a boot fails or on `Nimvello.reset()`. A `GetxService` that was `put` gets its `onClose` without it. |
| `context.onStop(stop)` | Runs as soon as `Nimvello.reset()` or a failed boot begins, and before any `onDispose` function, whatever the order of the plugins. End work here that uses what another plugin closes, such as a request whose answer goes into the database. |
| `context.addInterceptor(interceptor)` | Add a `ApiInterceptor` to the shared API client, after the built-in auth injector and any interceptors passed to `boot()`. |
| `context.onLogout(participant)` | Register a `LogoutAware` participant with the logout lifecycle registry. |
| `context.onBeforeLogout(id, hook)` | Shorthand for a `beforeLogout`-only hook — the common case (clear caches, cancel timers). `id` is [stable across versions](auth.md#lifecycle-hooks); the plugin's `name` works for one hook. |
| `context.onSession(SessionHook(...))` | Run at each sign-in (`onSignIn`, which the sign-in waits for) and when another instance replaced the session (`onForgetUser`). |
| `context.plugins` | Every plugin of this boot, also those that register later. |
| `context.measure(step, body)` | Time a part of `register` for the app's [boot report](packages/core.md#measure-startup). Runs `body` as is when the app does not measure startup. |
| `context.configExtension<T>()` | Retrieve a typed `NimvelloConfigExtension` the app registered on `NimvelloConfig.extensions`, so your plugin can read its own config without a bespoke parameter on `boot()`. |

## Registering plugins

Pass instances to `Nimvello.boot`:

```dart
await Nimvello.boot(
  config: myConfig,
  plugins: [
    const UploadsPlugin(),
    const AnalyticsPlugin(apiKey: 'xyz'),
  ],
);
```

Plugins register in list order, after every core service (auth, API, storage, etc.) is already available — so a plugin's `register` can safely call `context.find<ApiClient>()` or any other core service. `boot(api: ...)` can replace the client, so ask for [`ApiHttpClient`](packages/http.md#contract-and-fake) only when the plugin needs what belongs to Dio; the boot fails when the client isn't one.

## Work that can wait

The app waits for `register` before its first frame, so it should only do what that frame needs. Put platform channels, network calls and other slow work in `afterFirstFrame`:

```dart
@override
Future<void> afterFirstFrame(NimvelloContext context) async {
  await context.find<UploadService>().connect();
}
```

It runs once, after the first frame, at the same time as the other plugins', so don't rely on an order. `Nimvello.ready` completes when all of them are done. An error is printed and reported to the boot's `BootObserver`; it doesn't fail the boot or reach the app. `Nimvello.testBoot()` runs it before it returns.

A plugin that `extends NimvelloPlugin` gets an empty default. One that `implements NimvelloPlugin` has to add the method. See [Startup performance](performance.md).

Nothing reaches GetX until every plugin has registered. A boot that fails, for example because a plugin's `register` throws, and `Nimvello.reset()` then take the same path: the disposers run and the registrations are removed, in the reverse order of creation. A disposer that throws is reported to `FlutterError.onError` and the rest still run. `boot()` can be retried. A dependency a plugin registers with `Get.put` itself is outside this and stays, so use the context. Register the disposer right after you open something, so that a later failure in the same `register` still closes it.

### Notification adapters are plugins too

[`NimvelloNotificationsPlugin`](notifications.md#the-plugin) uses a plugin that implements `PushAdapter` or `LocalNotificationAdapter` as the app's adapter, wherever both are in the list; without that plugin, nothing does. It finds them in `context.plugins`, which is every plugin of the boot. The official ones, `FcmAdapter` and `LocalNotificationsAdapter`, work this way, and so can your own:

```dart
class OneSignalAdapter extends NimvelloPlugin implements PushAdapter {
  @override
  String get name => 'my_onesignal';

  @override
  Future<void> register(NimvelloContext context) async {}

  // init, requestPermission, getToken, ... as PushAdapter asks.
}
```

The first of each kind in the list is used. Adapters start after sign-in. One that can't start on a platform prints the reason in the debug console, and the app goes on without it.

An adapter that isn't a plugin goes in `pushAdapter:` or `localAdapter:` of [`NimvelloNotificationsPlugin`](notifications.md#the-plugin). These win over the list.

## Introspection

```dart
Nimvello.plugins;                    // List<NimvelloPlugin> — all registered, in order
Nimvello.plugin<UploadsPlugin>();    // UploadsPlugin? — typed lookup, or null if absent
```

This lets shared UI (e.g. a settings screen) conditionally show plugin-specific sections without a hard dependency on the plugin package.

## The official packages

Seven official packages are installable with `nimvello install <package>`:

- [`nimvello_offline`](packages/offline.md) — the reference implementation: connectivity awareness plus a write outbox, installed with `nimvello_db` as `plugins: [NimvelloDbPlugin(), NimvelloOfflinePlugin()]`.
- [`nimvello_db`](packages/db.md) — a cross-platform local database with an Eloquent-style query API, installed as `plugins: [NimvelloDbPlugin(location: DbLocation.applicationSupport)]`.
- [`nimvello_env`](packages/env.md) — Laravel-style `.env` config and dev/staging/prod flavors. Not a plugin: you call `NimvelloEnv.load()` before `Nimvello.boot()`.
- [`nimvello_fcm`](packages/fcm.md) — a Firebase Cloud Messaging `PushAdapter`, installed as `plugins: [FcmAdapter()]`. Firebase itself is yours to set up.
- [`nimvello_notifications`](packages/notifications.md) — the notifications plugin, installed as `plugins: [NimvelloNotificationsPlugin()]`.
- [`nimvello_local_notifications`](packages/local-notifications.md) — a `flutter_local_notifications`-backed `LocalNotificationAdapter`, installed as `plugins: [LocalNotificationsAdapter()]`.
- [`nimvello_flutter_ui`](packages/ui.md) — the design system. Not a plugin: it is applied through your app's `theme:`.

`nimvello install <package>` adds the dependency and, for a plugin, puts it into `plugins: [...]` in `lib/main.dart`. Steps that need you, such as Firebase's own setup, are printed.

Read any of the plugin pages alongside this one as a worked example of everything above.

---

**See also:** [API Client →](api-client.md) for `ApiInterceptor`, [Framework / App Boundary →](framework-app-boundary.md) for how core and app-owned code stay decoupled, [nimvello_offline →](packages/offline.md), [nimvello_db →](packages/db.md), [nimvello_fcm →](packages/fcm.md), and [nimvello_local_notifications →](packages/local-notifications.md) for real packages built on these contracts.
