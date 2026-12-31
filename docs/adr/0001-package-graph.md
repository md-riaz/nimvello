# ADR 0001 — Package graph for splitting `packages/nimvello`

- **Status:** Accepted; extraction is in progress.
- **Scope:** Inventory, target graph, and incremental package extraction with umbrella compatibility exports.

## Context

Before extraction, apps and official packages depended directly on `packages/nimvello`. That pulled in native pickers and storage even for a package like `nimvello_fcm`, which only needs `PushAdapter`. The generated tables below show the current dependency edges.

The tables below are generated from the source tree by `tool/check_docs.sh --write`, so they cannot drift from the code. CI fails if they are stale.

## Inventory

### Capability folders in `packages/nimvello/lib/src`

<!-- generated:core-inventory source=packages/nimvello/lib — do not edit; run tool/check_docs.sh --write -->
| Folder | Files | Exported files | Pub packages | Imports from other folders |
|---|---|---|---|---|
| `auth` | 2 | 2 | flutter, get, nimvello_auth | core, routing |
| `config` | 1 | 1 | nimvello_auth, nimvello_core, nimvello_http, nimvello_notifications | — |
| `core` | 3 | 3 | flutter, get, nimvello_auth, nimvello_core, nimvello_http, nimvello_media, nimvello_notifications, nimvello_storage | auth, config, features, feedback, http, localization, notifications, permissions, routing, validation |
| `data` | 3 | 3 | get, nimvello_core, nimvello_http | core, support, validation |
| `features` | 1 | 1 | flutter, get | core |
| `feedback` | 3 | 1 | get, material_ui | — |
| `http` | 1 | 1 | nimvello_http, nimvello_storage | config |
| `localization` | 1 | 1 | flutter, get | — |
| `media` | 1 | 1 | dio, nimvello_http, nimvello_media | core |
| `notifications` | 4 | 4 | flutter, get, nimvello_auth, nimvello_http, nimvello_notifications | features, permissions, routing |
| `permissions` | 2 | 1 | get, nimvello_auth | — |
| `routing` | 3 | 2 | flutter, get, nimvello_auth | config |
| `support` | 1 | 1 | — | — |
| `validation` | 3 | 3 | flutter, get, nimvello_auth, nimvello_http | core, localization |

Bold pub packages ship native code. Folder pairs that import each other (3): auth ↔ core; core ↔ features; core ↔ validation.
<!-- /generated:core-inventory -->

`nimvello.dart` also re-exports `package:get/get.dart`, so every app that imports Nimvello gets the whole GetX API.

### Local packages

<!-- generated:package-graph source=packages/*/pubspec.yaml — do not edit; run tool/check_docs.sh --write -->
| Package | Depends on (local) | Depends on (pub) |
|---|---|---|
| `nimvello` | `nimvello_auth`, `nimvello_core`, `nimvello_http`, `nimvello_media`, `nimvello_notifications`, `nimvello_storage` | `dio`, `get`, `material_ui` |
| `nimvello_app_updates` | — | `in_app_update_flutter`, `material_ui`, `url_launcher` |
| `nimvello_auth` | `nimvello_http`, `nimvello_storage` | `get` |
| `nimvello_cli` | — | `path`, `pub_semver`, `yaml` |
| `nimvello_core` | — | `get` |
| `nimvello_db` | `nimvello_core`, `nimvello_http` | `dio`, `drift`, `get`, `path`, `path_provider`, `sqlite3` |
| `nimvello_desktop` | `nimvello_core` | `app_links`, `ffi`, `get`, `nativeapi`, `nativeapi_flutter`, `path_provider`, `shared_preferences`, `tray_manager`, `win32`, `window_manager`, `windows_single_instance` |
| `nimvello_env` | `nimvello_core` | `get` |
| `nimvello_fcm` | `nimvello_core`, `nimvello_notifications` | `firebase_core`, `firebase_messaging` |
| `nimvello_flutter_ui` | — | `material_ui` |
| `nimvello_http` | — | `dio`, `get`, `logger` |
| `nimvello_lints` | — | `analysis_server_plugin`, `analyzer` |
| `nimvello_local_notifications` | `nimvello_core`, `nimvello_notifications` | `flutter_local_notifications`, `flutter_timezone`, `timezone` |
| `nimvello_media` | — | `file_picker`, `get`, `image_picker` |
| `nimvello_notifications` | — | — |
| `nimvello_offline` | `nimvello_auth`, `nimvello_core`, `nimvello_db`, `nimvello_http`, `nimvello_storage` | `connectivity_plus`, `dio`, `get` |
| `nimvello_realtime` | — | `resilient_ws` |
| `nimvello_storage` | — | `flutter_secure_storage`, `get`, `shared_preferences` |
<!-- /generated:package-graph -->

### What downstream packages use from `nimvello`

Read from each package's imports and usages:

| Package | Uses from `nimvello` | Could depend on instead |
|---|---|---|
| `nimvello_fcm` | `PushAdapter`, `NotificationConfig`, `NimvelloConfig` | `nimvello_notifications` |
| `nimvello_local_notifications` | `LocalNotificationAdapter` | `nimvello_notifications` |
| `nimvello_env` | `NimvelloPlugin`, `NimvelloContext`, `NimvelloConfig` | `nimvello_core` |
| `nimvello_db` | `NimvelloPlugin`, `NimvelloContext`, `Repository`, `RemoteDataSource`, `ApiException`, `NimvelloApiService`, `StorageService` | `nimvello_core`, `nimvello_http`, `nimvello_storage` |
| `nimvello_offline` | `Repository`, `NimvelloPlugin`, `NimvelloContext`, `ApiHttpClient`, `ApiInterceptor`, `ApiException`, `NimvelloStorage`, `AuthConfig` | `nimvello_core`, `nimvello_http`, `nimvello_storage`, `nimvello_auth`, `nimvello_db` |
| `nimvello_flutter_ui` | nothing | unchanged |

## What blocks a split today

**1. The facade is a hub.** `facade.dart` coordinates capabilities and controller feedback uses `Nimvello.feedback`. See [architecture](../architecture.md) for the UI boundary.

**2. `NimvelloConfig` aggregates capability config.** `config/config.dart` imports `auth/auth_user.dart` and `notifications/notification_config.dart`, and `auth_service.dart` reads `NimvelloConfig` back. `NimvelloPlugin` and lifecycle contracts now live in `nimvello_core`; the umbrella retains composed configuration and HTTP interceptor integration.

**3. Concrete cross-capability calls.**

| Edge | Where | Contract that would break it |
|---|---|---|
| `http → storage` | The umbrella's `NimvelloApiService` passes a token reader to `ApiHttpClient` | The standalone client uses a callback and has no storage dependency |
| `auth → storage`, `auth → http` | `auth_service.dart` | `TokenStore`; `nimvello_auth` depends on `nimvello_http` (one direction) |
| `auth ↔ routing` | `logout_coordinator.dart` calls `NimvelloNav`; `route_guard.dart` calls `Get.find<AuthService>()` | a session-state reader in core; logout redirect as a callback or navigator interface |
| `media → http` | `laravel_media_adapter.dart` in the umbrella | Move the adapter once `nimvello_http` can provide its upload service |
| `notifications → auth, http, features, permissions, routing` | `notification_service.dart`, `notification_remote_datasource.dart` | split contracts from the service (below) |

**4. GetX is everywhere.** 13 of 16 folders import `get`; only `config`, `support`, and `responsive` do not.

## Decision

### Target graph

```text
nimvello_core            plugin contract, lifecycle/logout registry, base config,
                       transport-independent result and error types
  ← nimvello_storage     key-value contract + secure-storage/shared-prefs implementation
  ← nimvello_http        Dio API service, interceptors, mock HTTP   (needs a token-store contract from core)
  ← nimvello_auth        auth service, session state, logout coordinator   (→ nimvello_http)
  ← nimvello_notifications   provider-neutral models, adapters, config
  ← nimvello_media       pickers, attachment models and state, upload contracts
  ← nimvello_db, nimvello_offline, nimvello_env, nimvello_fcm, nimvello_local_notifications

nimvello                 umbrella: the `Nimvello` facade, `NimvelloConfig` composition,
                       `Nimvello.boot`, GetX-based controllers, guards, permissions,
                       and features; re-exports the focused core packages
nimvello_flutter_ui              Flutter SDK + material_ui; no Nimvello package dependencies
nimvello_realtime        standalone Dart runtime; see the realtime dependency ADR
```

Rules:

1. No package below the umbrella depends on `nimvello`.
2. Local package dependencies are acyclic.
3. `nimvello_flutter_ui` may depend on the Flutter SDK and `material_ui`. It has no local Nimvello dependencies or direct GetX dependency.
4. The `Nimvello` facade, `Nimvello.boot`, and `NimvelloConfig` stay in the umbrella, because they compose every capability.

Rules 1, 2, and 3 all hold and are enforced by `tool/check_docs.sh`, along with "`nimvello` depends on no unpublished local cycle" and "every pub dependency `nimvello` declares is imported". Every capability package below `nimvello` has been repointed away from the umbrella package.

### GetX stays in the umbrella and in core for now

Extracting GetX is not part of this plan. Controllers, routing, guards, and service registration are built on it, and `docs/architecture.md` documents that as deliberate. `nimvello_core` will depend on `get` and `flutter`.

`nimvello_realtime` ships as a standalone Dart package. The app owns lifecycle wiring. See the [realtime dependency decision](../decisions/realtime-package.md) and [integration guide](../packages/realtime.md#app-integration).

### Extraction order

1. **`nimvello_notifications` contracts.** `push_adapter.dart`, `local_notification_adapter.dart`, `noop_push_adapter.dart`, `fcm_push_adapter.dart`, `notification_payload.dart`, `notification_config.dart`, and `notification_event.dart` import nothing outside `notifications/`. They can move first with no new contract. `notification_service.dart`, the repository, the remote data source, and `notify.dart` depend on auth, HTTP, features, permissions, and routing; they stay in the umbrella until those are extracted. `nimvello_fcm` and `nimvello_local_notifications` are then repointed and stop depending on `nimvello`.
2. **`nimvello_storage`.** `storage/` imports no other folder. Extracting it removes `flutter_secure_storage` and `shared_preferences` from core. Requires the `TokenStore` contract first, so HTTP and auth stop importing the concrete service.
3. **`nimvello_media`.** The picker contract and service, attachment model and mixin, and upload contract live in `nimvello_media`, with the picker and upload fakes in its `testing.dart`. It owns the `file_picker` and `image_picker` dependencies. The umbrella re-exports the package and keeps `Nimvello.media` and the HTTP-backed `LaravelMediaAdapter`. Attachment widgets remain app-owned.
4. **`nimvello_http`, then `nimvello_auth`.** The HTTP client, response configuration, types, interceptors, and mock API live in `nimvello_http`. The umbrella's `NimvelloApiService` connects the standalone client to `NimvelloConfig` and `TokenStore`. `nimvello_auth` now owns auth settings, user/session types, and `AuthService`, depending on `nimvello_http` and `nimvello_storage`; the umbrella-owned `LogoutCoordinator` implements its logout-handler contract because routing and lifecycle teardown still compose there.
5. **Extract `nimvello_core` and repoint `nimvello_env`, `nimvello_db`, and `nimvello_offline`.** The umbrella re-exports plugin, lifecycle, and repository contracts.

Each step keeps a compatibility re-export in `nimvello`, so app imports do not change.

### Compatibility exports and deprecation timeline

- **`0.x` series (current):** `package:nimvello/nimvello.dart` re-exports `nimvello_core`, `nimvello_storage`, `nimvello_http`, `nimvello_auth`, `nimvello_media`, and `nimvello_notifications` for full backward compatibility. No existing app import breaks.
- **`0.x` → `1.0.0`:** Capability packages depend on `nimvello_core` and sibling focused packages where needed. `nimvello_realtime` and `nimvello_flutter_ui` remain independent of the Nimvello runtime.
- **`1.0.0` (planned):** Standalone consumers import the focused packages directly; umbrella convenience re-exports remain documented in [v-next migration](../migration/v-next.md) before any removal.

### Contracts to define before moving code

Only where a verified import edge needs breaking:

- `TokenStore` — read/write/clear the bearer token. Breaks `http → storage` and `auth → storage`.
- A session reader (is the user authenticated, where to redirect) — breaks `routing → auth`.
- A logout redirect hook — breaks `auth → routing`.
- Per-capability config classes — break `config ↔ auth` and `config → notifications`.
- A `NimvelloPlugin` context that exposes interceptor registration without importing `NimvelloApiService`.

Not proposed: a `ApiHttpClient` abstraction. Nothing in the inventory needs it; Dio is used by `http`, `media`, `nimvello_db`, and `nimvello_offline` directly, and one implementation does not justify an interface.

## Done in this change

- Inventory and graph tables, generated and checked in CI.
- Graph rules 2 and 3, plus the two umbrella checks, enforced by `tool/check_docs.sh`.
- Removed `equatable` and `intl` from `packages/nimvello/pubspec.yaml`. Neither was imported anywhere in the repository.

## Open questions for approval

1. Synchronized versions across all packages are assumed. Confirm how `nimvello doctor` should check compatibility.
2. No size or build-time claim is made. Measuring one needs a baseline build.
