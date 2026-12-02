# ADR 0001 — Package graph for splitting `packages/velora`

- **Status:** Accepted; extraction is in progress.
- **Scope:** Inventory, target graph, and incremental package extraction with umbrella compatibility exports.

## Context

Before extraction, apps and official packages depended directly on `packages/velora`. That pulled in native pickers and storage even for a package like `velora_fcm`, which only needs `PushAdapter`. The generated tables below show the current dependency edges.

The tables below are generated from the source tree by `tool/check_docs.sh --write`, so they cannot drift from the code. CI fails if they are stale.

## Inventory

### Capability folders in `packages/velora/lib/src`

<!-- generated:core-inventory source=packages/velora/lib — do not edit; run tool/check_docs.sh --write -->
| Folder | Files | Exported files | Pub packages | Imports from other folders |
|---|---|---|---|---|
| `auth` | 1 | 1 | get, velora_auth | core, routing |
| `config` | 1 | 1 | velora_auth, velora_core, velora_http, velora_notifications | — |
| `core` | 3 | 3 | get, velora_auth, velora_core, velora_http, velora_media, velora_notifications, velora_storage | auth, config, features, feedback, http, notifications, permissions, routing, validation |
| `data` | 2 | 2 | get, velora_core | support, validation |
| `features` | 1 | 1 | get | core |
| `feedback` | 1 | 1 | — | — |
| `http` | 1 | 1 | velora_http, velora_storage | config |
| `media` | 1 | 1 | dio, get, velora_media | http |
| `notifications` | 4 | 4 | flutter, get, velora_auth, velora_notifications | features, http, permissions, routing |
| `permissions` | 1 | 1 | get, velora_auth | — |
| `routing` | 2 | 2 | flutter, get, velora_auth | config |
| `support` | 1 | 1 | — | — |
| `validation` | 3 | 3 | get | core |

Bold pub packages ship native code. Folder pairs that import each other (3): auth ↔ core; core ↔ features; core ↔ validation.
<!-- /generated:core-inventory -->

`velora.dart` also re-exports `package:get/get.dart`, so every app that imports Velora gets the whole GetX API.

### Local packages

<!-- generated:package-graph source=packages/*/pubspec.yaml — do not edit; run tool/check_docs.sh --write -->
| Package | Depends on (local) | Depends on (pub) |
|---|---|---|
| `velora` | `velora_auth`, `velora_core`, `velora_http`, `velora_media`, `velora_notifications`, `velora_storage` | `dio`, `get` |
| `velora_app_updates` | — | `in_app_update_flutter`, `material_ui`, `url_launcher` |
| `velora_auth` | `velora_http`, `velora_storage` | `get` |
| `velora_cli` | — | `path`, `pub_semver`, `yaml` |
| `velora_core` | — | `get` |
| `velora_db` | `velora_core`, `velora_http` | `dio`, `drift`, `get`, `path`, `path_provider`, `sqlite3` |
| `velora_desktop` | `velora_core` | `app_links`, `ffi`, `get`, `nativeapi`, `nativeapi_flutter`, `power_state_monitor`, `shared_preferences`, `tray_manager`, `win32`, `window_manager`, `windows_single_instance` |
| `velora_env` | `velora_core` | `get` |
| `velora_fcm` | `velora_notifications` | `firebase_core`, `firebase_messaging` |
| `velora_http` | — | `dio`, `get`, `logger` |
| `velora_lints` | — | `analyzer`, `custom_lint_builder` |
| `velora_local_notifications` | `velora_notifications` | `flutter_local_notifications`, `flutter_timezone`, `timezone` |
| `velora_media` | — | `file_picker`, `get`, `image_picker` |
| `velora_notifications` | — | — |
| `velora_offline` | `velora_auth`, `velora_core`, `velora_db`, `velora_http`, `velora_storage` | `connectivity_plus`, `dio`, `get` |
| `velora_realtime` | — | `resilient_ws` |
| `velora_storage` | — | `flutter_secure_storage`, `get`, `shared_preferences` |
| `velora_ui` | — | `material_ui` |
<!-- /generated:package-graph -->

### What downstream packages use from `velora`

Read from each package's imports and usages:

| Package | Uses from `velora` | Could depend on instead |
|---|---|---|
| `velora_fcm` | `PushAdapter`, `VeloraNotificationConfig`, `VeloraConfig` | `velora_notifications` |
| `velora_local_notifications` | `LocalNotificationAdapter` | `velora_notifications` |
| `velora_env` | `VeloraPlugin`, `VeloraContext`, `VeloraConfig` | `velora_core` |
| `velora_db` | `VeloraPlugin`, `VeloraContext`, `VeloraRepository`, `VeloraRemoteDataSource`, `ApiException`, `VeloraApiService`, `VeloraStorageService` | `velora_core`, `velora_http`, `velora_storage` |
| `velora_offline` | `VeloraRepository`, `VeloraPlugin`, `VeloraContext`, `VeloraHttpClient`, `VeloraApiInterceptor`, `ApiException`, `VeloraStorageService`, `VeloraAuthConfig` | `velora_core`, `velora_http`, `velora_storage`, `velora_auth`, `velora_db` |
| `velora_ui` | nothing | unchanged |

## What blocks a split today

**1. The facade is a hub.** `velora_facade.dart` coordinates capabilities and controller feedback uses `Velora.feedback`. See [architecture](../architecture.md) for the UI boundary.

**2. `VeloraConfig` aggregates capability config.** `config/velora_config.dart` imports `auth/auth_user.dart` and `notifications/notification_config.dart`, and `auth_service.dart` reads `VeloraConfig` back. `VeloraPlugin` and lifecycle contracts now live in `velora_core`; the umbrella retains composed configuration and HTTP interceptor integration.

**3. Concrete cross-capability calls.**

| Edge | Where | Contract that would break it |
|---|---|---|
| `http → storage` | The umbrella's `VeloraApiService` passes a token reader to `VeloraHttpClient` | The standalone client uses a callback and has no storage dependency |
| `auth → storage`, `auth → http` | `auth_service.dart` | `VeloraTokenStore`; `velora_auth` depends on `velora_http` (one direction) |
| `auth ↔ routing` | `logout_coordinator.dart` calls `VeloraNav`; `velora_route_guard.dart` calls `Get.find<AuthService>()` | a session-state reader in core; logout redirect as a callback or navigator interface |
| `media → http` | `laravel_media_adapter.dart` in the umbrella | Move the adapter once `velora_http` can provide its upload service |
| `notifications → auth, http, features, permissions, routing` | `notification_service.dart`, `notification_remote_datasource.dart` | split contracts from the service (below) |

**4. GetX is everywhere.** 13 of 16 folders import `get`; only `config`, `support`, and `responsive` do not.

## Decision

### Target graph

```text
velora_core            plugin contract, lifecycle/logout registry, base config,
                       transport-independent result and error types
  ← velora_storage     key-value contract + secure-storage/shared-prefs implementation
  ← velora_http        Dio API service, interceptors, mock HTTP   (needs a token-store contract from core)
  ← velora_auth        auth service, session state, logout coordinator   (→ velora_http)
  ← velora_notifications   provider-neutral models, adapters, config
  ← velora_media       pickers, attachment models and state, upload contracts
  ← velora_db, velora_offline, velora_env, velora_fcm, velora_local_notifications

velora                 umbrella: the `Velora` facade, `VeloraConfig` composition,
                       `Velora.boot`, GetX-based controllers, guards, permissions,
                       features, theme, generic UI; re-exports the packages above
velora_ui              depends on flutter only
```

Rules:

1. No package below the umbrella depends on `velora`.
2. Local package dependencies are acyclic.
3. `velora_ui` depends only on `flutter`.
4. The `Velora` facade, `Velora.boot`, and `VeloraConfig` stay in the umbrella, because they compose every capability.

Rules 1, 2, and 3 all hold and are enforced by `tool/check_docs.sh`, along with "`velora` depends on no unpublished local cycle" and "every pub dependency `velora` declares is imported". Every capability package below `velora` has been repointed away from the umbrella package.

### GetX stays in the umbrella and in core for now

Extracting GetX is not part of this plan. Controllers, routing, guards, and service registration are built on it, and `docs/architecture.md` documents that as deliberate. `velora_core` will depend on `get` and `flutter`.

Consequence: `velora_realtime`, which must be pure Dart, cannot depend on `velora_core` as drawn. Either it stands alone with its own lifecycle signal type, or `velora_core` is split into a pure-Dart contracts library and a Flutter/GetX binding. That choice is deferred to the realtime work and should be made with a spike, not here.

### Extraction order

1. **`velora_notifications` contracts.** `push_adapter.dart`, `local_notification_adapter.dart`, `noop_push_adapter.dart`, `fcm_push_adapter.dart`, `notification_payload.dart`, `notification_config.dart`, and `notification_event.dart` import nothing outside `notifications/`. They can move first with no new contract. `notification_service.dart`, the repository, the remote data source, and `velora_notify.dart` depend on auth, HTTP, features, permissions, and routing; they stay in the umbrella until those are extracted. `velora_fcm` and `velora_local_notifications` are then repointed and stop depending on `velora`.
2. **`velora_storage`.** `storage/` imports no other folder. Extracting it removes `flutter_secure_storage` and `shared_preferences` from core. Requires the `VeloraTokenStore` contract first, so HTTP and auth stop importing the concrete service.
3. **`velora_media`.** The picker service, attachment model and mixin, and upload contracts and mock adapter live in `velora_media`. It owns the `file_picker` and `image_picker` dependencies. The umbrella re-exports the package and keeps `Velora.media` and the HTTP-backed `LaravelMediaAdapter`. Attachment widgets remain app-owned.
4. **`velora_http`, then `velora_auth`.** The HTTP client, response configuration, types, interceptors, and mock API live in `velora_http`. The umbrella's `VeloraApiService` connects the standalone client to `VeloraConfig` and `VeloraTokenStore`. `velora_auth` now owns auth settings, user/session types, and `AuthService`, depending on `velora_http` and `velora_storage`; the umbrella-owned `LogoutCoordinator` implements its logout-handler contract because routing and lifecycle teardown still compose there.
5. **Extract `velora_core` and repoint `velora_env`, `velora_db`, and `velora_offline`.** The umbrella re-exports plugin, lifecycle, and repository contracts.

Each step keeps a compatibility re-export in `velora`, so app imports do not change.

### Compatibility exports and deprecation timeline

- **`0.x` series (current):** `package:velora/velora.dart` re-exports `velora_core`, `velora_storage`, `velora_http`, `velora_auth`, `velora_media`, and `velora_notifications` for full backward compatibility. No existing app import breaks.
- **`0.x` → `1.0.0`:** Capability packages (`velora_env`, `velora_db`, `velora_offline`, `velora_desktop`, `velora_realtime`, `velora_fcm`, `velora_local_notifications`, `velora_app_updates`) depend directly on `velora_core` and sibling focused packages, never on `velora`.
- **`1.0.0` (planned):** Standalone consumers import the focused packages directly; umbrella convenience re-exports remain documented in [v-next migration](../migration/v-next.md) before any removal.

### Contracts to define before moving code

Only where a verified import edge needs breaking:

- `VeloraTokenStore` — read/write/clear the bearer token. Breaks `http → storage` and `auth → storage`.
- A session reader (is the user authenticated, where to redirect) — breaks `routing → auth`.
- A logout redirect hook — breaks `auth → routing`.
- Per-capability config classes — break `config ↔ auth` and `config → notifications`.
- A `VeloraPlugin` context that exposes interceptor registration without importing `VeloraApiService`.

Not proposed: a `VeloraHttpClient` abstraction. Nothing in the inventory needs it; Dio is used by `http`, `media`, `velora_db`, and `velora_offline` directly, and one implementation does not justify an interface.

## Done in this change

- Inventory and graph tables, generated and checked in CI.
- Graph rules 2 and 3, plus the two umbrella checks, enforced by `tool/check_docs.sh`.
- Removed `equatable` and `intl` from `packages/velora/pubspec.yaml`. Neither was imported anywhere in the repository.

## Open questions for approval

1. Is `velora_core` allowed to depend on `get` and `flutter`, with realtime handled separately as described?
2. Synchronized versions across all packages are assumed. Confirm how `velora doctor` should check compatibility.
3. No size or build-time claim is made. Measuring one needs a baseline build.
