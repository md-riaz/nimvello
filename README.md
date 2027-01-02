# Nimvello

Rapid Flutter app development with less code, for any JSON API.

[Build your first Nimvello app](docs/first-app.md) with a users list that runs without a backend.

Nimvello is a batteries-included Flutter DX framework for Android, iOS, web, and desktop apps from one codebase. It works with any JSON API — REST or otherwise — and handles bearer-token auth, storage, routing, permissions, and more, with plugins for notifications and the rest, so you can focus on building features.

```sh
dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
nimvello new blog
cd blog
flutter run
```

A new app has Android, iOS, and web folders. For desktop, add `--platforms=android,ios,web,windows,macos,linux`. CI builds a new app on all three desktop systems; [what works on each](docs/packages/desktop.md#build-a-nimvello-app-for-desktop) differs.

Requires Flutter 3.50.0+ / Dart 3.14.0+ — see [Toolchain baseline](docs/toolchain.md).

## Packages

- `packages/nimvello` — runtime framework package.
- `packages/nimvello_cli` — scaffolding CLI.
- `examples/expense_book` — a generated app with login, offline expenses, English and Bangla, and its own API (see [Example apps](docs/examples.md)).
- `examples/claude_clone` — hand-built reference example app.
- `examples/nimvello_chat` — WhatsApp-style offline-first messaging demo built on `nimvello_db` + `nimvello_offline` (see [Example apps](docs/examples.md)).
- `examples/nimvello_catalog` — network-first catalog/reader demo built on `nimvello_db`'s `NimvelloCachedRepository` (see [Example apps](docs/examples.md)).
- `examples/nimvello_ui_gallery` — showcase app for the `nimvello_flutter_ui` design system ([live demo](https://md-riaz.github.io/nimvello/gallery/)).

## MVP scope

- Constructor-injected runtime: controllers extend `NimvelloController` / `NimvelloFormController` / `NimvelloPaginatedController`; repositories extend `ApiRepository`, and the module factories that `nimvello new` / `make:module` generate wire them together.
- Facade-style API: `Nimvello.api`, `Nimvello.auth`, `Nimvello.storage`, `Nimvello.nav`, `Nimvello.feedback`, `Nimvello.permission`.
- Bearer-token auth by default, or your own `AuthDriver` ([custom drivers](docs/auth.md#custom-drivers)); app-level mock repositories for local UI/API testing (see [Getting Started](docs/getting-started.md)).
- Role and permission UI helpers backed by server-enforced authorization.
- CRUD module scaffolding and conventions for controller -> repository -> API, with optional service and data source layers.
- Notification module scaffolding with remote push, local notification, in-app notification center, and a no-op default push adapter.
- AI-ready generated app context in `.ai/`.
- Official installable packages via `nimvello install <package>` — see [Installable packages](#installable-packages).

## Installable packages

<!-- generated:installable-packages source=packages/nimvello_cli/lib/nimvello_cli.dart — do not edit; run tool/check_docs.sh --write -->
| Package | What it is | Wiring | Docs |
|---|---|---|---|
| `nimvello_core` | Shared plugin and logout lifecycle contracts. | Re-exported by the Nimvello umbrella | [core](docs/packages/core.md) |
| `nimvello_realtime` | Cursor polling, raw WebSockets, and missed-event recovery. | `plugins: [NimvelloRealtimePlugin()]` (automatic) | [realtime](docs/packages/realtime.md) |
| `nimvello_auth` | Authentication service, user/session types, and auth settings. | Composed by Nimvello.boot() (automatic) | [auth](docs/packages/auth.md) |
| `nimvello_offline` | Offline-first data layer: connectivity, write outbox, optimistic repository over nimvello_db. | `plugins: [NimvelloOfflinePlugin()]` (automatic) | [offline](docs/packages/offline.md) |
| `nimvello_db` | Reactive local database on drift (native and web WASM SQLite). | `plugins: [NimvelloDbPlugin(...)]` (automatic) | [db](docs/packages/db.md) |
| `nimvello_env` | `.env` config and dev/staging/prod flavors. | `await NimvelloEnv.load()` in `main()` (manual) | [env](docs/packages/env.md) |
| `nimvello_notifications` | Notifications: inbox, server calls, taps and adapter contracts. | `plugins: [NimvelloNotificationsPlugin()]` (automatic) | [notifications](docs/packages/notifications.md) |
| `nimvello_fcm` | Firebase Cloud Messaging push adapter. | `plugins: [FcmAdapter()]` (automatic), then set up Firebase | [fcm](docs/packages/fcm.md) |
| `nimvello_local_notifications` | On-device local notifications adapter. | `plugins: [LocalNotificationsAdapter()]` (automatic) | [local-notifications](docs/packages/local-notifications.md) |
| `nimvello_desktop` | Desktop lifecycle: close-to-tray, single instance, protocol activation, auto-start, suspend/resume. | Manual — construct `DesktopCoordinator` in `main()` | [desktop](docs/packages/desktop.md) |
| `nimvello_http` | Typed Dio requests, API errors, interceptors, and mock APIs. | Manual — construct `ApiHttpClient` | [http](docs/packages/http.md) |
| `nimvello_media` | File and image picking, reactive attachments, and upload contracts. | `plugins: [NimvelloMediaPlugin()]` (automatic) | [media](docs/packages/media.md) |
| `nimvello_app_updates` | Official-store update checks and installation for Android and Windows. | `plugins: [NimvelloAppUpdatesPlugin()]` (automatic) | [app-updates](docs/packages/app-updates.md) |
| `nimvello_flutter_ui` | Material theme presets, tokens, and composite components. | `theme: ThemePreset.aurora.light()` on your app (manual) | [ui](docs/packages/ui.md) |
<!-- /generated:installable-packages -->

## Architecture rule

Controllers extend `NimvelloController` (or `NimvelloFormController` / `NimvelloPaginatedController`) and own screen-only UI state. Services are plain classes owning business logic. Repositories own data access. Everything is wired by plain constructor dependency injection in each module's factory — no `Get.lazyPut`, no `Bindings` subclass required. See [Architecture](docs/architecture.md) for the full walkthrough.

```text
View -> Controller -> Service -> Repository -> DataSource -> Nimvello core
```

`examples/claude_clone` is a hand-built reference app showing this pattern at a larger scale, including app-owned mock data sources swapped in for local development.

## CLI examples

Run these from the app directory:

```sh
nimvello make:auth
nimvello make:module posts --crud
nimvello make:notifications
nimvello make:pwa
nimvello install:push --fcm
nimvello install:push --local
nimvello install nimvello_db
nimvello doctor
```

`nimvello help` lists every command. To work on the CLI itself, see [Commands](docs/commands.md#working-on-the-cli).

## Docs

Start with `docs/README.md` for architecture, auth/logout safety, API, permissions, scaffolding, notifications, commands, and AI-ready notes.
