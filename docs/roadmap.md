# Roadmap

## MVP

- Core Nimvello runtime package.
- CLI scaffolding package.
- Reference Flutter app (`examples/claude_clone`).
- Laravel Sanctum auth defaults.
- API, storage, navigation, feedback, permission, form, and error helpers.
- Constructor-injected controller/service/repository layer.

## Shipped

- Package split into `nimvello`, `nimvello_cli`, `nimvello_lints`, `nimvello_offline`, `nimvello_db`, `nimvello_env`, `nimvello_fcm`, `nimvello_local_notifications`, and `nimvello_flutter_ui`.
- Shared runtime contracts, auth, HTTP, media, notification contracts, and storage extracted into focused packages. The `nimvello` umbrella re-exports them — see the [package graph ADR](adr/0001-package-graph.md).
- Optional Material theme foundation (`nimvello_flutter_ui`): presets, tokens, and composite components — see [nimvello_flutter_ui](packages/ui.md) for the component list.
- Push and on-device notifications through the optional `nimvello_fcm` and `nimvello_local_notifications` adapters.
- `.env` config and flavors (`nimvello_env`).
- Toolchain baseline of Flutter 3.47 / Dart 3.13 — see [Toolchain baseline](toolchain.md).
- Multi-page documentation site (mkdocs).
- Reactive local database (`nimvello_db`) on drift — native and web (WASM SQLite, persisted via OPFS/IndexedDB), with an Eloquent-style query API plus `watch*` reactive reads.
- Offline-first data layer (`nimvello_offline`) — connectivity awareness, an offline outbox for writes that replays on reconnect, and a reactive, optimistic offline-first repository layered over `nimvello_db`.
- Installable, offline-capable web (PWA): `nimvello make:pwa` scaffolds a manifest and a service worker that caches the app shell and `nimvello_db`'s WASM assets.
- Version-aware lookup in the CLI: `nimvello search`, `component`, `docs`, and `manifest` answer from a project's installed packages, with JSON envelopes and stable error codes — see [Agent Tooling](agent-tooling.md).
- Source-owned page templates through `nimvello template` and a read-only stdio server through `nimvello mcp` — see [Commands](commands.md) and [Agent Tooling](agent-tooling.md).
- Standalone realtime package with cursor polling, raw WebSocket connections, and missed-event recovery — see [nimvello_realtime](packages/realtime.md).
- Provider-neutral native notifications (`NimvelloNativeNotifications`) with action buttons, text inputs, activation tracking, and Windows toast support via `flutter_local_notifications 23.0.1`.
- CRUD scaffolding with an adaptive app shell, a responsive data table, and Material detail and form pages. `nimvello make:module <name> --crud` registers the index and child routes in a generated app's router. See [Scaffolding](scaffolding.md#scaffold-a-crud-module).
- Six GetX and UI lint rules load through Dart's native analyzer plugin API. See [Toolchain baseline](toolchain.md#analyzer-plugin).

## Later

1. **Make component guidance discoverable.** Surface keyboard behavior, labels callers need to supply, and theme overrides in the installed component registry. Start with the adaptive shell, data table, and form components, then expose the metadata through `nimvello component`.
2. **Support durable outgoing realtime mutations.** Define what gets persisted, when a mutation is acknowledged, and how retries avoid duplicate writes. Keep backend-specific protocols as a separate follow-up.
3. **Add backend presets as integrations need them.** Each preset should include an end-to-end example and document its auth and response formats.
