# Plugins

**What you'll do:** Understand Velora's modular ecosystem model, author a `VeloraPlugin`, and register it via `Velora.boot(plugins: [...])`.

---

## The model: lean core, official packages

Velora's core (`package:velora`) stays deliberately small — auth, API client, permissions, notifications, storage, routing. Everything else is meant to ship as its own package: `velora_offline`, `velora_db`, `velora_analytics`, `velora_chat`, or whatever your app needs — installed from `pub.dev` and wired in at boot, the same way a Laravel app pulls in a Composer package and publishes its service provider.

You've already seen this philosophy in a few places:

- **`PushAdapter`** — swap in `FcmPushAdapter` or your own provider without touching `NotificationService`.
- **`VeloraUploadAdapter`** — plug in S3, Cloudinary, or a local disk adapter for media uploads.
- **`VeloraApiInterceptor`** — add logging, retries, or auth refresh to the shared Dio client.

`VeloraPlugin` generalizes this: instead of one extension point per subsystem, a plugin gets a single hook — `register(VeloraContext)` — that runs after all core services are wired, and from there can register its own services, add interceptors, and hook into logout, all through one typed surface.

## Authoring a plugin

Implement `VeloraPlugin`:

```dart
import 'package:velora/velora.dart';

class OfflinePlugin extends VeloraPlugin {
  const OfflinePlugin();

  @override
  String get name => 'velora_offline';

  @override
  Future<void> register(VeloraContext context) async {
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

## `VeloraContext` API

`register` receives a `VeloraContext`, the only surface a plugin needs — it never touches GetX or `Velora.*` directly:

| Method | Purpose |
|---|---|
| `context.config` | The `VeloraConfig` passed to `boot()`. |
| `context.put<T>(dependency)` | Register a permanent singleton, resolvable elsewhere via `Get.find<T>()` or your own facade getter. |
| `context.find<T>()` / `context.isRegistered<T>()` | Resolve or probe for a dependency (yours or core's). |
| `context.addInterceptor(interceptor)` | Add a `VeloraApiInterceptor` to the shared API client, after the built-in auth injector and any interceptors passed to `boot()`. |
| `context.onLogout(participant)` | Register a `VeloraLogoutAware` participant with the logout lifecycle registry. |
| `context.onBeforeLogout(hook)` | Shorthand for a `beforeLogout`-only hook — the common case (clear caches, cancel timers). |
| `context.configExtension<T>()` | Retrieve a typed `VeloraConfigExtension` the app registered on `VeloraConfig.extensions`, so your plugin can read its own config without a bespoke parameter on `boot()`. |

## Registering plugins

Pass instances to `Velora.boot`:

```dart
await Velora.boot(
  config: myConfig,
  plugins: [
    const OfflinePlugin(),
    const AnalyticsPlugin(apiKey: 'xyz'),
  ],
);
```

Plugins register in list order, after every core service (auth, API, storage, notifications, media, etc.) is already available — so a plugin's `register` can safely call `context.find<VeloraApiService>()` or any other core service.

## Introspection

```dart
Velora.plugins;                    // List<VeloraPlugin> — all registered, in order
Velora.plugin<OfflinePlugin>();    // OfflinePlugin? — typed lookup, or null if absent
```

This lets shared UI (e.g. a settings screen) conditionally show plugin-specific sections without a hard dependency on the plugin package.

## The official packages

Six official packages are installable with `velora install <package>`:

- [`velora_offline`](packages/offline.md) — the reference implementation: connectivity awareness plus an offline write queue, installed as `plugins: [VeloraOfflinePlugin()]`.
- [`velora_db`](packages/db.md) — a cross-platform local database with an Eloquent-style query API, installed as `plugins: [VeloraDbPlugin()]`.
- [`velora_env`](packages/env.md) — Laravel-style `.env` config and dev/staging/prod flavors, installed as `plugins: [VeloraEnvPlugin()]`.
- [`velora_fcm`](packages/fcm.md) — a Firebase Cloud Messaging `PushAdapter`, wired as `Velora.boot(pushAdapter: VeloraFcmAdapter())`.
- [`velora_local_notifications`](packages/local-notifications.md) — a `flutter_local_notifications`-backed `LocalNotificationAdapter`, wired as `Velora.boot(localAdapter: VeloraLocalNotificationsAdapter())`.
- [`velora_flutter_ui`](packages/ui.md) — the design system. Not a plugin and not a boot argument: it is applied through your app's `theme:`.

`velora_offline`, `velora_db`, and `velora_env` are built on the `VeloraPlugin`/`VeloraContext` contract described above, and `velora install <package>` can fully auto-wire them into `plugins: [...]`. `velora_fcm` and `velora_local_notifications` are a different shape: instead of a `VeloraPlugin`, each ships a single adapter class passed to a *named* `Velora.boot()` argument (`pushAdapter:`/`localAdapter:` — the same extension points `PushAdapter`/`LocalNotificationAdapter` mentioned earlier on this page). `wirePluginIntoBoot` only knows how to splice into the `plugins:` list, so it cannot auto-wire a named argument — and `velora_fcm` additionally requires manual Firebase platform setup (`flutterfire configure`, `Firebase.initializeApp()`) that no CLI can perform for you anyway. For those two, `velora install <package>` adds the pub dependency and prints the manual wiring/setup steps instead of touching `main()`.

Note that `velora_env` is a special case even among the plugin-wired packages: its primary API, the static `VeloraEnv` facade, is designed to be used in `main()` *before* `Velora.boot()` runs at all (e.g. to build `VeloraConfig.apiBaseUrl` from a loaded `.env` value) — `VeloraEnvPlugin` itself is only needed for DI/introspection. See [velora_env →](packages/env.md) for the full boot sequence.

Read any of the five pages alongside this one as a worked example of everything above.

---

**See also:** [API Client →](api-client.md) for `VeloraApiInterceptor`, [Framework / App Boundary →](framework-app-boundary.md) for how core and app-owned code stay decoupled, [velora_offline →](packages/offline.md), [velora_db →](packages/db.md), [velora_env →](packages/env.md), [velora_fcm →](packages/fcm.md), and [velora_local_notifications →](packages/local-notifications.md) for real packages built on these contracts.
