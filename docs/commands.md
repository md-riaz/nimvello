# Commands

Install the CLI once, from Git while the packages aren't on pub.dev:

```sh
dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
```

Run the same command again to update it. Then use `nimvello` from the generated app directory. Every generated app also has the CLI as a dev dependency, so `dart run nimvello_cli` works there without a global install.

## CLI commands

`nimvello help` prints the same list.

<!-- generated:cli-commands source=packages/nimvello_cli/lib/nimvello_cli.dart — do not edit; run tool/check_docs.sh --write -->
| Command | What it does |
|---|---|
| `nimvello new <name> [--platforms=<list>] [--with-users] [--no-platforms] [--no-pub-get] [--force]` | Create a Nimvello app for Android, iOS, and web, or for the listed platforms, optionally starting with a sample users list. |
| `nimvello list` | List available commands. |
| `nimvello make:migration <name>` | Generate a database migration. |
| `nimvello make:repository <name>` | Generate a data repository. |
| `nimvello make:module <name> [<field>:<type>...] [--crud] [--form] [--full \| --offline]` | Generate a module: factory, routes, model, repository, controller, and pages, for fields such as amount:number. --full adds a service and a data source. --offline keeps the records on the device and sends the changes later. |
| `nimvello make:auth` | Add login and logout: the login page, its route, and a guard that sends guests there. |
| `nimvello make:theme [--preset <aurora\|meadow\|neutral\|corporate>] [--font <family>] [--force]` | Generate an app theme from a nimvello_flutter_ui preset. |
| `nimvello make:lang <locale>` | Add a language: copy lang/en.json and add the locale to the app config. |
| `nimvello make:notifications [--force]` | Add nimvello_notifications, and generate a notifications page and badge. |
| `nimvello make:pwa [--force]` | Write a production web manifest and an offline service worker. |
| `nimvello install:push --fcm \| --local [--force]` | Add nimvello_notifications and write FCM or local-notification setup reminders. |
| `nimvello install <package> [--no-pub-get] [--no-wire]` | Add an official Nimvello package and wire it into Nimvello.boot() when it can be. |
| `nimvello doctor` | Check the nimvello dependency, Nimvello.boot() wiring, unwired plugins, the Linux runner and build tools, the managed AGENTS.md section, and the Flutter/Dart baseline. |
| `nimvello make:agents [--dry-run]` | Write or refresh the managed Nimvello section in AGENTS.md. |
| `nimvello search <query> [--type <type>] [--limit <n>] [--json]` | Search components, templates, docs topics, packages, and commands. |
| `nimvello template [<id>] [--dry-run] [--json] [--force]` | List, inspect, or generate a source-owned template. |
| `nimvello component [<name>] [--detail brief\|full] [--source] [--json]` | Describe a nimvello_flutter_ui export from the installed version, or list them all. |
| `nimvello docs [<topic>] [--json]` | Print a documentation topic, or list the topics. |
| `nimvello manifest [--json]` | Describe this CLI: commands, packages, output types, and error codes. |
| `nimvello mcp [--project <path>]` | Run the local read-only MCP stdio server. |
<!-- /generated:cli-commands -->

`nimvello doctor` also reports missing notification adapters, direct database
setup for offline-first use, incompatible declared package constraints, and
missing FCM configuration files in the standard Android and iOS locations.
It scans Dart files under `lib/` for supported plugin, desktop coordinator,
notification adapter, and direct package usage. This is a text-based check;
custom wiring may need manual review.

## Runtime package

```bash
cd packages/nimvello
flutter pub get
flutter analyze
flutter test
```

## Working on the CLI

Run it from a checkout of this repository. An app created this way depends on the checkout by path.

```bash
cd packages/nimvello_cli
dart pub get
dart analyze
dart test
dart run nimvello_cli new admin_panel
```

The commands above run fine from `packages/nimvello_cli` because `dart run nimvello_cli new admin_panel` creates a fresh app elsewhere. `make:*` and `install*` generators, though, read and write files in the **current directory's app** (`pubspec.yaml`, `lib/`, `web/`), so run them from that app's root instead. `dart run nimvello_cli` there runs the checkout's CLI, as `nimvello` does for an installed one — e.g. after `cd admin_panel`:

```bash
cd admin_panel
dart run nimvello_cli make:auth
dart run nimvello_cli make:module users --crud
dart run nimvello_cli make:notifications
dart run nimvello_cli make:pwa
dart run nimvello_cli install:push --fcm
dart run nimvello_cli install:push --local
dart run nimvello_cli install nimvello_offline
```

## Example app

```bash
cd examples/claude_clone
flutter pub get
flutter run
flutter test
```

`examples/claude_clone` is a hand-built reference app (not CLI-generated) that exercises Nimvello at a larger scale. Generated apps (from `nimvello new`) use the same `flutter pub get` / `flutter run` / `flutter test` commands from their own root.

## Lookup commands

`search`, `component`, `docs`, and `manifest` read from the packages the project has installed and accept `--json`. `make:agents` writes the managed section in `AGENTS.md`. See [Agent Tooling](agent-tooling.md) for the options, the JSON envelope, and the error codes.

## Platforms

`nimvello new` makes Android, iOS, and web folders. Pass `--platforms=android,ios,web,windows,macos,linux` to add desktop, and see [what works on each system](packages/desktop.md#build-a-nimvello-app-for-desktop).

## Language command

`make:lang bn` copies `lang/en.json` to `lang/bn.json` and adds `'bn'` to `locales` in `lib/main.dart`. It keeps an existing file, and prints the line to add when it can't find the list. See [Localization](localization.md).

## Notification commands

`make:notifications` writes a notifications page and an unread badge under `lib/app/modules/notifications`, plus `.ai/notifications.md` and platform reminder docs. It installs `nimvello_notifications` first, as `install:push` does. Both widgets use the shipped `NimvelloNotifications.notify`; add the route to the page yourself. This command, `install:push`, and `make:pwa` keep a file that you changed unless you pass `--force`.

`install:push --fcm` writes `web/firebase-messaging-sw.js` and reminders for Android, iOS, Web, and Laravel. Install `nimvello_fcm` for the push adapter. Placeholder Firebase credentials must be replaced by the app team.

`install:push --local` writes the setup reminders without requiring FCM server credentials. Install `nimvello_local_notifications` for the adapter.

## PWA command

`make:pwa` writes a production `web/manifest.json` (real name/description, `display: standalone`, `orientation: any`, neutral colors, the existing maskable icon set) in place of an unchanged `flutter create` default. It also generates `web/service_worker.js` and registers it in `web/index.html`, so the app shell (and `nimvello_db`'s Web WASM assets) still cache for offline use now that Flutter no longer ships a default service worker. It then prints a checklist covering offline data and how to test the result. Run it from the app root; it requires a `web/` directory (`flutter create --platforms web .` first if you don't have one yet). See [Web & PWA →](pwa.md) for the full guide.

## Installing a plugin package

`install <package>` is the Laravel-style "install a package and it's wired for you" step for the Nimvello plugin ecosystem:

1. Adds the package as a dependency in `pubspec.yaml` (idempotent — running it again does not duplicate the entry).
2. For `NimvelloPlugin` packages, wires the plugin into `lib/main.dart` by adding the package import and inserting the plugin expression into the `plugins: [...]` list passed to `Nimvello.boot(...)` (creating the list if `Nimvello.boot` has no `plugins:` argument yet). Also idempotent. Other packages are not wired; their manual steps are printed instead.
3. Runs `flutter pub get` (falling back to `dart pub get`) to fetch the new dependency, unless `--no-pub-get` is passed.

Flags:

- `--no-wire` — only add the pubspec dependency; skip editing `lib/main.dart`.
- `--no-pub-get` — skip running `pub get` (useful in CI or when offline).

Installable packages:

<!-- generated:installable-packages source=packages/nimvello_cli/lib/nimvello_cli.dart — do not edit; run tool/check_docs.sh --write -->
| Package | What it is | Wiring | Docs |
|---|---|---|---|
| `nimvello_core` | Shared plugin and logout lifecycle contracts. | Re-exported by the Nimvello umbrella | [core](packages/core.md) |
| `nimvello_realtime` | Cursor polling, raw WebSockets, and missed-event recovery. | Explicit host construction and lifecycle hooks | [realtime](packages/realtime.md) |
| `nimvello_auth` | Authentication service, user/session types, and auth settings. | Composed by Nimvello.boot() (automatic) | [auth](packages/auth.md) |
| `nimvello_offline` | Offline-first data layer: connectivity, write outbox, optimistic repository over nimvello_db. | `plugins: [NimvelloOfflinePlugin()]` (automatic) | [offline](packages/offline.md) |
| `nimvello_db` | Reactive local database on drift (native and web WASM SQLite). | `plugins: [NimvelloDbPlugin(...)]` (automatic) | [db](packages/db.md) |
| `nimvello_env` | `.env` config and dev/staging/prod flavors. | `await NimvelloEnv.load()` in `main()` (manual) | [env](packages/env.md) |
| `nimvello_notifications` | Notifications: inbox, server calls, taps and adapter contracts. | `plugins: [NimvelloNotificationsPlugin()]` (automatic) | [notifications](packages/notifications.md) |
| `nimvello_fcm` | Firebase Cloud Messaging push adapter. | `plugins: [FcmAdapter()]` (automatic), then set up Firebase | [fcm](packages/fcm.md) |
| `nimvello_local_notifications` | On-device local notifications adapter. | `plugins: [LocalNotificationsAdapter()]` (automatic) | [local-notifications](packages/local-notifications.md) |
| `nimvello_desktop` | Desktop lifecycle: close-to-tray, single instance, protocol activation, auto-start, suspend/resume. | Manual — construct `DesktopCoordinator` in `main()` | [desktop](packages/desktop.md) |
| `nimvello_http` | Typed Dio requests, API errors, interceptors, and mock APIs. | Manual — construct `ApiHttpClient` | [http](packages/http.md) |
| `nimvello_media` | File and image picking, reactive attachments, and upload contracts. | `plugins: [NimvelloMediaPlugin()]` (automatic) | [media](packages/media.md) |
| `nimvello_app_updates` | Official-store update checks and installation for Android and Windows. | `plugins: [NimvelloAppUpdatesPlugin()]` (automatic) | [app-updates](packages/app-updates.md) |
| `nimvello_flutter_ui` | Material theme presets, tokens, and composite components. | `theme: ThemePreset.aurora.light()` on your app (manual) | [ui](packages/ui.md) |
<!-- /generated:installable-packages -->

Packages marked *automatic* are `NimvelloPlugin`s and get spliced into `plugins: [...]`. Packages marked *manual* only get the pubspec dependency; the command prints the remaining wiring steps. A package comes from the same place as the app's `nimvello`: its Git repository, its path, or pub.dev.

```bash
nimvello install nimvello_offline
```
