# Plugins

**What you'll do:** Understand Nimvello's modular ecosystem model, author a `NimvelloPlugin`, and register it via `Nimvello.boot(plugins: [...])`.

---

## The model: lean core, official packages

Nimvello's core (`package:nimvello`) stays deliberately small — auth, API client, permissions, notifications, storage, routing. Everything else is meant to ship as its own package: `nimvello_offline`, `nimvello_db`, `nimvello_analytics`, `nimvello_chat`, or whatever your app needs — installed from `pub.dev` and wired in at boot, the same way a Laravel app pulls in a Composer package and publishes its service provider.

You've already seen this philosophy in a few places:

- **`PushAdapter`** — swap in `FcmAdapter` or your own provider without touching `NotificationService`.
- **`UploadAdapter`** — plug in S3, Cloudinary, or a local disk adapter for media uploads.
- **`ApiInterceptor`** — add logging, retries, or auth refresh to the shared Dio client.

`NimvelloPlugin` generalizes this: instead of one extension point per subsystem, a plugin gets a single hook — `register(NimvelloContext)` — that runs after all core services are wired, and from there can register its own services, add interceptors, and hook into logout, all through one typed surface.

## Authoring a plugin

Implement `NimvelloPlugin`:

```dart
import 'package:nimvello/nimvello.dart';

class OfflinePlugin extends NimvelloPlugin {
  const OfflinePlugin();

  @override
  String get name => 'nimvello_offline';

  @override
  Future<void> register(NimvelloContext context) async {
    final queue = OfflineQueueService();
    context.put<OfflineQueueService>(queue);

    // Intercept requests to enqueue them when offline.
    context.addInterceptor(OfflineQueueInterceptor(queue));

    // Flush any pending user-scoped state on logout.
    context.onBeforeLogout(() async {
      await queue.clearUserScope();
    });
  }
}
```

## `NimvelloContext` API

`register` receives a `NimvelloContext`, the only surface a plugin needs — it never touches GetX or `Nimvello.*` directly:

| Method | Purpose |
|---|---|
| `context.config` | The `NimvelloConfig` passed to `boot()`. |
| `context.put<T>(dependency)` | Register a permanent singleton, resolvable elsewhere via `Get.find<T>()` or your own facade getter. |
| `context.find<T>()` / `context.isRegistered<T>()` | Resolve or probe for a dependency (yours or core's). |
| `context.addInterceptor(interceptor)` | Add a `ApiInterceptor` to the shared API client, after the built-in auth injector and any interceptors passed to `boot()`. |
| `context.onLogout(participant)` | Register a `LogoutAware` participant with the logout lifecycle registry. |
| `context.onBeforeLogout(hook)` | Shorthand for a `beforeLogout`-only hook — the common case (clear caches, cancel timers). |
| `context.measure(step, body)` | Time a part of `register` for the app's [boot report](packages/core.md#measure-startup). Runs `body` as is when the app does not measure startup. |
| `context.configExtension<T>()` | Retrieve a typed `NimvelloConfigExtension` the app registered on `NimvelloConfig.extensions`, so your plugin can read its own config without a bespoke parameter on `boot()`. |

## Registering plugins

Pass instances to `Nimvello.boot`:

```dart
await Nimvello.boot(
  config: myConfig,
  plugins: [
    const OfflinePlugin(),
    const AnalyticsPlugin(apiKey: 'xyz'),
  ],
);
```

Plugins register in list order, after every core service (auth, API, storage, notifications, media, etc.) is already available — so a plugin's `register` can safely call `context.find<ApiClient>()` or any other core service. `boot(api: ...)` can replace the client, so ask for [`ApiHttpClient`](packages/http.md#contract-and-fake) only when the plugin needs what belongs to Dio; the boot fails when the client isn't one.

## Work that can wait

The app waits for `register` before its first frame, so it should only do what that frame needs. Put platform channels, network calls and other slow work in `afterFirstFrame`:

```dart
@override
Future<void> afterFirstFrame(NimvelloContext context) async {
  await context.find<OfflineQueueService>().connect();
}
```

It runs once, after the first frame, at the same time as the other plugins' and the notification start, so don't rely on an order. `Nimvello.ready` completes when all of them are done. An error is printed and reported to the boot's `BootObserver`; it doesn't fail the boot or reach the app. `Nimvello.testBoot()` runs it before it returns.

A plugin that `extends NimvelloPlugin` gets an empty default. One that `implements NimvelloPlugin` has to add the method. See [Startup performance](performance.md).

When `boot()` fails, for example because a plugin's `register` throws, it removes everything it registered, including what plugins registered with `context.put` and `context.lazyPut`. `Nimvello.isBooted` is `false` again and `boot()` can be retried. A dependency a plugin registers with `Get.put` itself stays, so use the context.

### Notification adapters are plugins too

A plugin that implements `PushAdapter` or `LocalNotificationAdapter` is used as the app's adapter. The official ones, `FcmAdapter` and `LocalNotificationsAdapter`, work this way, and so can your own:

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

An adapter that isn't a plugin goes in `pushAdapter:` or `localAdapter:` of `Nimvello.boot()`. These win over the list.

## Introspection

```dart
Nimvello.plugins;                    // List<NimvelloPlugin> — all registered, in order
Nimvello.plugin<OfflinePlugin>();    // OfflinePlugin? — typed lookup, or null if absent
```

This lets shared UI (e.g. a settings screen) conditionally show plugin-specific sections without a hard dependency on the plugin package.

## The official packages

Six official packages are installable with `nimvello install <package>`:

- [`nimvello_offline`](packages/offline.md) — the reference implementation: connectivity awareness plus an offline write queue, installed as `plugins: [NimvelloOfflinePlugin()]`.
- [`nimvello_db`](packages/db.md) — a cross-platform local database with an Eloquent-style query API, installed as `plugins: [NimvelloDbPlugin(location: DbLocation.applicationSupport)]`.
- [`nimvello_env`](packages/env.md) — Laravel-style `.env` config and dev/staging/prod flavors, installed as `plugins: [NimvelloEnvPlugin()]`.
- [`nimvello_fcm`](packages/fcm.md) — a Firebase Cloud Messaging `PushAdapter`, installed as `plugins: [FcmAdapter()]`. Firebase itself is yours to set up.
- [`nimvello_local_notifications`](packages/local-notifications.md) — a `flutter_local_notifications`-backed `LocalNotificationAdapter`, installed as `plugins: [LocalNotificationsAdapter()]`.
- [`nimvello_flutter_ui`](packages/ui.md) — the design system. Not a plugin: it is applied through your app's `theme:`.

`nimvello install <package>` adds the dependency and puts the plugin into `plugins: [...]` in `lib/main.dart`. Steps that need you, such as Firebase's own setup, are printed.

Note that `nimvello_env` is a special case: its primary API, the static `NimvelloEnv` facade, is designed to be used in `main()` *before* `Nimvello.boot()` runs at all (e.g. to build `NimvelloConfig.apiBaseUrl` from a loaded `.env` value) — `NimvelloEnvPlugin` itself is only needed for DI/introspection. See [nimvello_env →](packages/env.md) for the full boot sequence.

Read any of the five pages alongside this one as a worked example of everything above.

---

**See also:** [API Client →](api-client.md) for `ApiInterceptor`, [Framework / App Boundary →](framework-app-boundary.md) for how core and app-owned code stay decoupled, [nimvello_offline →](packages/offline.md), [nimvello_db →](packages/db.md), [nimvello_env →](packages/env.md), [nimvello_fcm →](packages/fcm.md), and [nimvello_local_notifications →](packages/local-notifications.md) for real packages built on these contracts.
