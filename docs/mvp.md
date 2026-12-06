# MVP Scope

Nimvello MVP focuses on Laravel-like productivity for Flutter apps.

## In scope

- Flutter runtime package in `packages/nimvello`.
- Dart CLI in `packages/nimvello_cli`.
- Reference Flutter app in `examples/claude_clone`.
- Laravel REST API defaults.
- Sanctum token authentication defaults.
- Role and permission helpers.
- GetX declarative routing (`GetPage`/`Navigator`).
- Dependency injection via plain constructor injection in each module's factory, controllers, and services.
- CRUD-oriented scaffolding.

## Already shipped beyond the original MVP

- Multi-page documentation site (built with mkdocs; see `docs/`).
- Package split into focused libraries: `nimvello` (runtime), `nimvello_cli` (scaffolding), `nimvello_lints`, `nimvello_offline`, `nimvello_db`, `nimvello_env`, `nimvello_fcm`, `nimvello_local_notifications`, and `nimvello_flutter_ui`.
- Reactive local database (`nimvello_db`) on drift — native and web (WASM SQLite), with an Eloquent-style API and `watch*` reactive reads.
- Offline-first data layer (`nimvello_offline`): connectivity, an offline outbox for writes, and a reactive, optimistic offline-first repository over `nimvello_db`.
- Installable, offline-capable web (PWA) via `nimvello make:pwa` (manifest + a service worker caching the app shell and `nimvello_db`'s WASM assets).

## Out of scope for MVP

- Firebase as a general backend (Firestore/Auth) — though `nimvello_fcm` provides an optional Firebase Cloud Messaging push adapter.
- Supabase.
- GraphQL.

## Architecture anchor

Controllers extend `NimvelloController` / `NimvelloFormController` / `NimvelloPaginatedController` and own their own screen-local Rx state. Module/business services are plain classes wired by constructor injection in each module's factory — no `Bindings` subclasses. (Genuinely app-wide *session* state is the one place a `GetxService` is appropriate in app code — see [architecture › Where shared state lives](architecture.md#where-shared-state-lives).)
