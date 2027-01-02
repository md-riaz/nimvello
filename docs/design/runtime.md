# Design: runtime and notifications plugin (WP 4.3)

Status: implemented. Approved by the owner on 2027-01-01, including the two recommendations at the end.

## Problem

`Nimvello` (`packages/nimvello/lib/src/core/facade.dart`) keeps its state in statics and in GetX.

| Gap | Cause |
|---|---|
| `static late NimvelloConfig config` throws `LateInitializationError` before boot | No object that says "booted" |
| A failed boot is undone through a hand-kept `undo` list and `makeRoom` | Services are published to GetX while boot still runs |
| A second `boot()` without `reset()` keeps the first `AuthService` | `Get.put` keeps an existing instance |
| Every app carries notifications | The umbrella builds `NimvelloNotify` itself; `enabled: false` only skips startup |

## Runtime

```dart
final class NimvelloRuntime {
  final NimvelloConfig config;
  final NimvelloStorage storage;
  final ApiClient api;
  final AuthService auth;
  final NimvelloNav nav;
  final FeedbackPresenter feedback;
  final PermissionService permission;
  final FeatureService feature;
  final List<NimvelloPlugin> plugins;
  Future<void> get ready;
  Future<void> dispose();
}
```

- The facade holds one `NimvelloRuntime?`. `Nimvello.x` reads it; before boot it throws a `StateError` that says to call `boot`.
- Boot builds the services with constructor arguments. Nothing is visible in GetX until every plugin has registered.
- Each service and plugin registration records how to dispose it in the runtime being built. A failed boot and `reset()` run the same `dispose()`. There is no second teardown path.
- `dispose()` first runs the stop functions (`onStop`), all before it returns, and waits for them: sign-ins and notifications end at once, and the outbox finishes the write it is sending before the database closes, in any plugin order. Then the disposers run.
- Plugins resolve and publish through `NimvelloContext` (`find`, `put`). `Get.find<T>()` works for app code once boot returns.
- `boot()` on a booted app throws `StateError`. A boot that failed can be retried.

## Notifications plugin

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

NimvelloNotifications.notify.fetch();
```

- `NimvelloNotify`, `NotificationService`, the repository, the data source and the fakes move from `nimvello` to `nimvello_notifications`. The umbrella no longer depends on it.
- The small interfaces it needs from the umbrella (permission check, feature check, navigation) move to `nimvello_core`, so the package does not depend on `nimvello`.
- The plugin starts after first frame, starts for the user on sign-in and stops in a logout cleanup hook (`nimvello.notifications`). The auth callbacks in `boot` that do this today are removed.
- `nimvello install nimvello_notifications` wires it; `install:push` and `make:notifications` install it first.

## Breaking changes

- `Nimvello.notify`, the `boot` parameters `notify`, `pushAdapter`, `localAdapter`, `onNotificationTap`, and `NimvelloConfig.notifications` are removed.
- `Nimvello.config` is read-only.
- A second `boot()` throws.
- A plugin that used `Get.find` for a framework service inside `register` must use `context.find`.

## Proof

- Fail boot at each step (storage, auth, each plugin): GetX holds nothing of Nimvello and the next boot succeeds.
- `dispose()` order is the reverse of creation, and one failing disposer does not skip the rest.
- Without the plugin, the app has no notification package in its dependency graph.
- Existing notification behaviour tests move with the code and pass.

## Decisions for the owner

| # | Question | Recommendation | Cost |
|---|---|---|---|
| 1 | Second `boot()` without `reset()` | Throw | An app that boots twice on purpose must call `reset()` first |
| 2 | Notifications leave the umbrella | Yes, same rule as media (WP 2.8) | Every app using notifications adds the package and the plugin |
