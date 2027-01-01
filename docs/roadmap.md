# Roadmap

## MVP

- Core Nimvello runtime package.
- CLI scaffolding package.
- Reference Flutter app (`examples/claude_clone`).
- Laravel Sanctum auth defaults.
- API, storage, navigation, feedback, permission, form, and error helpers.
- Constructor-injected controllers and repositories, with `ApiRepository` for REST resources. Services and data sources are optional layers.

## Shipped

- Package split into `nimvello`, `nimvello_cli`, `nimvello_lints`, `nimvello_offline`, `nimvello_db`, `nimvello_env`, `nimvello_fcm`, `nimvello_local_notifications`, and `nimvello_flutter_ui`.
- Shared runtime contracts, auth, HTTP, media, notification contracts, and storage extracted into focused packages. The `nimvello` umbrella re-exports them, except the optional `nimvello_media` — see the [package graph ADR](adr/0001-package-graph.md).
- Optional Material theme foundation (`nimvello_flutter_ui`): presets, tokens, and composite components — see [nimvello_flutter_ui](packages/ui.md) for the component list.
- Push and on-device notifications through the optional `nimvello_fcm` and `nimvello_local_notifications` adapters.
- `.env` config and flavors (`nimvello_env`).
- Toolchain baseline of Flutter 3.50 / Dart 3.14 — see [Toolchain baseline](toolchain.md).
- Multi-page documentation site (mkdocs).
- Reactive local database (`nimvello_db`) on drift — native and web (WASM SQLite, persisted via OPFS/IndexedDB), with an Eloquent-style query API plus `watch*` reactive reads.
- Offline-first data layer (`nimvello_offline`) — connectivity awareness, an offline outbox for writes that replays on reconnect, and a reactive, optimistic offline-first repository layered over `nimvello_db`.
- Installable, offline-capable web (PWA): `nimvello make:pwa` scaffolds a manifest and a service worker that caches the app shell and `nimvello_db`'s WASM assets.
- Version-aware lookup in the CLI: `nimvello search`, `component`, `docs`, and `manifest` answer from a project's installed packages, with JSON envelopes and stable error codes — see [Agent Tooling](agent-tooling.md).
- Source-owned page templates through `nimvello template` and a read-only stdio server through `nimvello mcp` — see [Commands](commands.md) and [Agent Tooling](agent-tooling.md).
- Standalone realtime package with cursor polling, raw WebSocket connections, missed-event recovery, and opt-in durable outgoing delivery with an app-owned store and server commit acknowledgements — see [nimvello_realtime](packages/realtime.md).
- One local notification contract (`LocalNotificationAdapter`) with action buttons, text inputs and activation tracking; buttons are shown on Windows toasts via `flutter_local_notifications`.
- CRUD scaffolding with an adaptive app shell, a responsive data table, and Material detail and form pages. `nimvello make:module <name> --crud` registers the index and child routes in a generated app's router. See [Scaffolding](scaffolding.md#scaffold-a-crud-module).
- Six GetX and UI lint rules load through Dart's native analyzer plugin API. See [Toolchain baseline](toolchain.md#analyzer-plugin).
- Installed component guidance for the adaptive shell, data table, search field, and expandable form sections: keyboard behavior, caller-supplied labels, and supported theme overrides in human and JSON `nimvello component` details. See [Agent Tooling](agent-tooling.md#nimvello-component).
- App creation without a checkout, and login with its route, guard and logout from one command: `nimvello new` and `nimvello make:auth`. See [Scaffolding](scaffolding.md#start-a-new-app).
- [Authenticated Users walkthrough](first-app.md#authenticate-and-read-users-from-your-api) for the Laravel Sanctum scaffold, with endpoint and response contracts.

## Later

- **Add backend presets as integrations need them.** Each preset should include an end-to-end example and document its auth and response formats.
- **Redesign for one owner per responsibility** (work packages in the [redesign spec](redesign-spec.md)), in this order:
  1. Safety net: CLI golden tests and a generated-app build matrix.
  2. Fewer packages: merge `http`, `auth`, `storage` and `notifications` into `nimvello`, merge `db` with `offline`, keep one standard entry point per capability, remove duplicates and narrow public exports.
  3. Typed failures and results instead of error strings.
  4. One auth session state machine. Signing in over a live session is refused.
  5. One database outbox for queued writes. A plain `api.post` is never queued.
  6. One runtime object behind the facade; notifications as a plugin.
  7. Split the CLI and the desktop coordinator.
- **No new features** in `nimvello_realtime`, `nimvello_app_updates` or desktop input automation during the redesign.
