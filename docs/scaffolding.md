# 7 — Scaffold a Module

**What you'll do:** Use the Nimvello CLI to generate a complete CRUD module — model, repository, controller, and pages — then understand what was generated and how to extend it.

---

## Start a new app

Create a brand new Nimvello-powered Flutter app:

```sh
dart pub global activate --source git https://github.com/md-riaz/nimvello.git --git-path packages/nimvello_cli
nimvello new my_app
```

The first line installs the CLI and is needed once. `nimvello new` runs `flutter create` for Android, iOS, and web, writes the app, and fetches its packages. It also gives Android release builds network access, which Flutter's template grants to debug builds only. Pass `--platforms=android,windows` to choose others; on macOS, `nimvello new` also adds the network entitlement. See [Build a Nimvello app for desktop](packages/desktop.md#build-a-nimvello-app-for-desktop). Pass `--no-platforms --no-pub-get` to write the app files only, which needs no Flutter. In a folder that already has a `pubspec.yaml` or `lib/main.dart`, `nimvello new` stops; `--force` overwrites the app files there and keeps the rest of `AGENTS.md`. It also refuses names that would break the app, such as `flutter`, `get`, `material`, or a Dart reserved word. Its `main()` prints [startup timings](performance.md) in debug and profile builds, and its Android, iOS and web launch screens have the background of its theme. The app includes a constructor-injected dashboard, a theme file, its texts in `lang/en.json` (see [Localization](localization.md)), `.ai/` context files, and an `AGENTS.md` with the managed lookup section described in [Agent Tooling](agent-tooling.md). It also writes a `README.md` that says how to run the app, set `API_BASE_URL`, and what each platform needs; a README that was there before is kept. The generated `pubspec.yaml` declares `nimvello_flutter_ui` for the app's adaptive navigation and `nimvello_cli` as a dev dependency.

In `main()`, initialize Flutter before loading any configuration that needs platform bindings. Await `Nimvello.boot()`, then do any app-specific setup that needs Nimvello (such as registering feature flags or restoring app state). Resolve the startup route after its dependencies are ready, and pass it as `initialRoute` to the app widget in `runApp`. The default is `/dashboard` and the route starts directly after bootstrap. The app's `material_ui` `MaterialApp` uses `Get.key` so that `Nimvello.nav` and the generated `AppRouter.onGenerateRoute` use the same navigator. Its `GetObserver(null, Get.routing)` records the open route: `Get.currentRoute` and `Get.arguments` follow it, and `Nimvello.nav.to` and `off` do nothing, returning `null`, for the route that is already open.

The generated app passes `MaterialFeedbackPresenter` from `package:nimvello/material.dart` to `Nimvello.boot`. It uses the app's `ScaffoldMessenger` to queue success and error snackbars. Its confirmation dialog shows the supplied title, message, and button labels. Destructive confirmations use the theme's error color for the confirm action. Canceling or dismissing returns `false`.

Use `nimvello list` or `nimvello --help` to list commands, and `nimvello new --help` (or `-h`) for command usage.

Pass `--with-users` to start on a registered `/users` route backed by sample data. The Users screen shares the app navigation with Dashboard and any CRUD features you add later. The list, controller, and data loader are in `lib/app/modules/users/users_module.dart`. Follow the [first app tutorial](first-app.md) to add an email field and connect your API.

The new app takes the Nimvello packages from where the CLI came from: the Git repository it was activated from (and its `--git-ref`, if you gave one), the checkout it runs in, or pub.dev once the packages are published. `flutter pub upgrade` moves a Git app to the newest commit.

## Scaffold auth

Add the login screen and auth flow:

```sh
nimvello make:auth
```

In a generated app this is the whole setup:

- `lib/app/modules/auth/` gets the login page, its controller, and a `LogoutButton` for any app bar.
- `app_routes.dart` gets `AppRoutes.login`, and `app_router.dart` gets two cases above the others. Guests see the login page in place of every route, including deep links, and continue to that route after signing in. A signed-in user who opens `/login` goes to the start route.
- The generated Dashboard and Users pages get the logout button.
- `test/modules/auth/auth_flow_test.dart` checks the guest and logout flow. The generated start test now signs a user in with `Nimvello.actingAs`.

To let guests open a route, such as a registration page, put its case above `_ when !Nimvello.auth.check` in `AppRouter.onGenerateRoute`.

The command keeps files that already exist, so it is safe to run again. When the app has its own router or auth module, it writes the missing files and prints the steps that are left. `Nimvello.authOnly` is only for `GetPage` routes in a `GetMaterialApp`; see [Protect routes](auth.md#protect-routes).

## Scaffold a theme

```sh
nimvello make:theme --preset meadow --font "Inter"
```

Writes `lib/resources/theme/app_theme.dart` with light and dark themes from
`nimvello_flutter_ui`. Add `nimvello_flutter_ui` to your app's dependencies. The preset defaults to
`aurora`; `meadow`, `neutral`, and `corporate` are also available. The font is
optional and must be available to the app. Pass `--force` to replace an existing
theme file.

## Scaffold a CRUD module

Generate a complete feature module for any resource:

```sh
nimvello make:module users --crud
```

Writes `lib/app/modules/users/` containing:

```
users/
  users_module.dart          ← UsersModule wires repository → controller; UsersRoutes holds the paths
  users_model.dart
  users_repository.dart      ← extends ApiRepository<UsersModel, int>, calls Nimvello.api
  users_controller.dart      ← extends NimvelloFormController
  pages/
    users_index_page.dart
    users_show_page.dart     ← --crud only
    users_form_page.dart     ← --crud only; creates and edits
```

It also writes `test/modules/users/users_controller_test.dart` with a starter
controller test. If `.ai/module-map.json` exists, the CLI adds the module's
name and index route while preserving existing entries.

There is no `bindings/` directory and no `Bindings` subclass: `${ClassName}Module` is a plain class with a static `controller()` factory method that constructs the repository and the controller by hand with constructor injection — the same pattern `nimvello new` uses for its generated modules.

### Fields

Without fields, a module has a `name`. Pass the fields of your records after the name of the module, and the CLI writes them into every file:

```sh
nimvello make:module expenses --crud name amount:number spent_on:date note:text:nullable
```

| Type | In the model | In the form |
|---|---|---|
| `text` (default) | `String` | a text field, up to 255 characters |
| `number` | `num` | a text field that takes a number |
| `integer` | `int` | a text field that takes a whole number |
| `date` | `DateTime?` | a date picker |
| `bool` | `bool` | a switch |

- Write the names as your API does, in snake_case. The model has `spentOn` for `spent_on`, and dates are sent as `2026-12-23`.
- A field is required in the form unless it ends in `:nullable`.
- The first field names the record in the list and on the details page. The list shows the first four fields, the other pages show all of them.
- The labels are in `lang/`, if the app has `lang/en.json`: `expenses.spent_on` is "Spent on". A label that would take the place of another text of the module gets a key like `posts.title_field`.

Fields are for a new module with `--crud` or `--offline`. The files are yours afterwards, and the CLI doesn't change them, so add a later field by hand: in the model, the form, the list, and the details page. An offline module also needs [a new migration](#a-module-that-works-offline).

### The repository

`ApiRepository` has `index`, `show`, `store`, `update`, and `destroy` for a REST resource. It accepts records with or without a `data` envelope. The generated repository only names the endpoint and the model:

```dart
class UsersRepository extends ApiRepository<UsersModel, int> {
  const UsersRepository() : super('/users', UsersModel.fromJson);
}
```

Override a method where your API differs, or add one. `parse` reads a record from a reply:

```dart
Future<UsersModel> suspend(int id) async {
  final response = await Nimvello.api.post<UsersModel>(
    '$endpoint/$id/suspend',
    parser: parse,
  );
  return response.data!;
}
```

#### UUIDs and other text ids

The generated module uses `int` ids. When your API has text ids, change these after generating:

1. In the repository, `ApiRepository<UsersModel, String>`.
2. In the model, `final String? id;`, read with `json['id']?.toString()`.
3. In the controller, the route helpers, and the pages, `String id` for `int id`.
4. In `app_router.dart`, take the id from the path:

    ```dart
    (['', 'users', final id], _) => page(/* as generated */),
    (['', 'users', final id, 'edit'], _) => page(/* as generated */),
    ```

### All layers with `--full`

`make:module users --crud --full` also writes a service and a remote data source, and separate create and edit pages:

```
users/
  users_module.dart                    ← factory: wires dataSource → repository → service → controller
  users_routes.dart                    ← route name constants for this module
  models/
    users_model.dart
  data/
    users_remote_data_source.dart      ← calls Nimvello.api
    users_repository.dart              ← implements Repository<UsersModel, int>
  services/
    users_service.dart                 ← plain class, not GetxService
  controllers/
    users_controller.dart              ← extends NimvelloFormController
  pages/
    users_index_page.dart
    users_show_page.dart               ← --crud only
    users_create_page.dart             ← --crud only
    users_edit_page.dart               ← --crud only
```

[Architecture](architecture.md#when-to-add-a-service-or-a-data-source) says when those layers are worth having. You can also add one of them to a small module by hand.

Run `make:module` from the app's root: it stops unless `pubspec.yaml` there has `nimvello` in `dependencies`.

A module keeps the layout it was made with. Running `make:module` again on a module that has a `controllers/` or `services/` directory works as if you passed `--full`, so modules from an earlier CLI version stay as they are. `--full` on a small module stops with an error.

### A module that works offline

```sh
nimvello make:module notes --offline title body:text:nullable
```

This writes the same seven files as `--crud`, for records that live in the [local database](packages/db.md) first. The list opens without a connection, and what the user creates, edits, or deletes meanwhile is sent when the connection is back.

- With `--offline`, it prints what your server has to do: take the app's ids, apply a write only once by its `Idempotency-Key`, allow the headers in CORS, and list all records without pages. See [Offline-first](packages/offline.md#your-server-must-apply-a-write-only-once).
- It installs `nimvello_db` and `nimvello_offline` if the app lacks them, and the list page [tells the user about a change that the server refuses](packages/offline.md#tell-the-user-about-a-refused-write). Nothing is discarded by itself: the record is marked as not saved, and in place of the edit form the user gets the server's message with Retry and Discard.
- `lib/database/migrations/create_notes_migration.dart` makes the table, and `lib/database/schema.dart` lists it. A logout empties the table.
- The repository extends [`OfflineFirstRepository`](packages/offline.md#offline-first-reactive-local-store--write-sync). The index page listens to the table, and `pull()` syncs with the server when the page opens and on a refresh.
- Ids are UUIDs that the app makes, so your API has to accept the `id` it receives in `POST /notes`.

To add a field later, add it to the model and the pages, and add its column with a new migration (`nimvello make:migration add_color_to_notes`). While the app hasn't run with the table yet, you can change the first migration instead. The model's `fromJson` reads the table as well as the server's answer; see [what to keep in mind](packages/offline.md#write-it-by-hand).

### Routes and pages

In a fresh `nimvello new` app, open **Users** from the dashboard's navigation or start the app at `/users`. The CLI registers the CRUD routes and the Users destination at the marked insertion points in `lib/app/routes/app_router.dart`. The app owns its `AdaptiveShell`, which draws bottom navigation on phones and a rail on wider screens. The index uses `ResponsiveDataTable` with named routes for its row and toolbar actions. The create and edit routes open the same form page; with an `id` it loads and updates that record. The server's validation messages appear under their fields (see [Forms](forms.md)). The edit route loads the record identified by the URL, so a direct link works without visiting the index first.

The index enables **Create** once its current request finishes. Returning from a CRUD route refreshes the list.

The pages move with `Nimvello.nav` and ask before a delete with `Nimvello.feedback.confirm`. A fresh app is set up for both. In another app, give the `MaterialApp` `navigatorKey: Get.key` and pass `feedback: const MaterialFeedbackPresenter()` to `Nimvello.boot`: without the key the pages don't move, and without a presenter a delete throws a `StateError`. In a widget test of a page, boot with `Nimvello.testBoot(feedback: FakeFeedback(confirms: true))`.

| Path | Route helper |
|---|---|
| `/users` | `UsersRoutes.index` |
| `/users/create` | `UsersRoutes.create` |
| `/users/42` | `UsersRoutes.show(42)` |
| `/users/42/edit` | `UsersRoutes.edit(42)` |

`AppRouter.page` creates and starts one controller from `UsersModule.controller` for each mounted route. It retains that instance while the route is covered and closes it when Flutter disposes the route. Record routes expect the decimal spelling produced by `UsersRoutes.show` and `UsersRoutes.edit`. Unrecognized paths and invalid IDs reach the app's unknown-route page. See [Architecture](architecture.md#wiring-plain-constructor-injection-the-default).

The pages call the resource endpoint through the generated repository. Set the app's API base URL and adapt the endpoint and fields to your backend. Run `flutter pub get` after the CLI adds `nimvello_flutter_ui` to an existing app's pubspec. The CLI uses the same sibling path or Git source as `nimvello`, or the package catalog's hosted constraint. `nimvello_flutter_ui` remains a separate dependency for apps that use its widgets.

Without `--crud`, add `--form` to get the form page and a **Create** button on the index that opens it. A `--crud` module already has the form page, so `--form` changes nothing there. In a `--full` module, `--form` adds a separate validation example with its own controller, opened by the index's **Open form** action. Both form pages get a route in `app_router.dart`, which the index opens with `Nimvello.nav`: `/users/create`, or `/users/form` in a `--full` module. If the router lacks the insertion points, or the form page or a small module's `users_module.dart` was changed, the CLI prints the case to add. It does not register the index, so register `/users` yourself (below); until then, saving on a `/users/create` page opened by a direct link ends on the unknown-route page.

To add `--form` to an existing module, rerun the generator with the flags the module was made with. The CLI adds the button to an existing index if its contents exactly match the current template generated without `--form`. For a customized or older index, the CLI preserves the file and prints the lines to add.

If a module already has a customized controller, or one from an older CLI version, and is missing CRUD pages, generate a reference scaffold under a different name and adapt the pages to that controller. If an older controller declares a resource `update` method, rename that method and its callers to `updateRecord` to avoid overriding GetX's controller method.

When generating a missing CRUD index, the CLI upgrades an exact copy of the generated non-CRUD route helper: `users_module.dart`, or `users_routes.dart` in a `--full` module. If the route helper is customized, the CLI preserves it and skips scaffolding. Generate a reference CRUD module under a different name, adapt its index to your route helpers, and register the routes manually. The generated index expects `create` as a static string and `show(int id)` and `edit(int id)` as static methods returning strings.

### Wire a custom or older router

When the router lacks the generated insertion points, a route conflicts, or the generator retains a customized module, the CLI prints the paths to register manually. Import the module and its pages. Keep existing route cases first and use the generated `AppRouter.page` helper for controller ownership. For example, call this from the existing router before its unknown-route fallback:

```dart
Route<dynamic>? usersRoute(RouteSettings settings) {
  final uri = Uri.tryParse(settings.name ?? '');
  if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
  final segments = uri.path.split('/');
  final record = segments.length >= 3 ? segments[2] : '';
  final parsedId = int.tryParse(record, radix: 10);
  final id = parsedId?.toString() == record ? parsedId : null;
  final page = switch ((segments, id)) {
    (['', 'users'], _) => (UsersController c) => UsersIndexPage(controller: c),
    (['', 'users', 'create'], _) => (UsersController c) => UsersFormPage(controller: c),
    (['', 'users', _], final int id) => (UsersController c) => UsersShowPage(controller: c, id: id),
    (['', 'users', _, 'edit'], final int id) => (UsersController c) => UsersFormPage(controller: c, id: id),
    _ => null,
  };
  if (page == null) return null;
  return AppRouter.page(settings, create: UsersModule.controller, builder: page);
}
```

A `--full` module has `UsersCreatePage` and `UsersEditPage` in place of `UsersFormPage`. Import `UsersController` for this example and add `UsersRoutes.index` to your app's navigation. If your app uses another router, use its route lifecycle to own controllers created by the same factory. When the CLI cannot edit your pubspec safely, add `nimvello_flutter_ui` to `dependencies` and fetch it before running the generated pages. Without `--crud`, `make:module` generates an index that you can register with the same `AppRouter.page` helper.

## Run a health check

```sh
nimvello doctor
```

Read-only checks against the current directory: `pubspec.yaml` exists and depends on `nimvello`; `lib/main.dart` exists and calls `Nimvello.boot(...)`; any installable plugin package (see `nimvello install`, below) that's already a pubspec dependency but isn't actually wired into `Nimvello.boot(plugins: [...])`; and the detected Dart/Flutter versions against the required baseline (Dart >=3.14.0, Flutter >=3.50.0 — see [Toolchain baseline](toolchain.md)). On Linux, in an app with a `linux/` folder, it also looks for `clang++`, `cmake`, `ninja`, `pkg-config`, GTK 3, and `libsecret-1`. A missing/misconfigured `nimvello` dependency is a hard failure (nonzero exit); everything else — missing `main.dart`, a missing `Nimvello.boot()` call, an unwired plugin, a Flutter or Dart SDK that is missing or below the baseline — is reported as a warning and still exits `0`.

## Install a plugin package

```sh
nimvello install nimvello_offline
```

Adds the package to `pubspec.yaml`, wires its plugin into `Nimvello.boot(plugins: [...])` in `lib/main.dart`, and runs `pub get` — the Laravel-style "install and it's wired for you" step. Pass `--no-wire` to skip editing `main.dart` or `--no-pub-get` to skip fetching dependencies.

When `nimvello` uses a path or Git dependency, the installed package uses the same source and a sibling package path; an app from pub.dev gets the version of the CLI. These packages are not on pub.dev yet, so they need an app that takes Nimvello from Git: `nimvello_app_updates`, `nimvello_desktop`, `nimvello_env`, `nimvello_fcm`, `nimvello_lints`, `nimvello_local_notifications`, and `nimvello_realtime`. A package from Git that other Nimvello packages use too, such as `nimvello_db`, also goes under `dependency_overrides`. Pub can't see otherwise that both are the same.

## Scaffold database files

`nimvello make:migration create_users` writes `lib/database/migrations/create_users_migration.dart` with the next version and adds it to `lib/database/schema.dart`. Write the SQL changes in it. If your app sets up its database another way, the command prints what to add. `nimvello make:repository users` writes `lib/app/data/users_repository.dart` for app-specific data access. Existing files are not overwritten.

## All CLI commands

| Command | What it does |
|---|---|
| `nimvello new <name>` | Create an app that is ready to run |
| `nimvello make:auth` | Add login, its route and guard, and logout |
| `nimvello make:theme [--preset <preset>] [--font <family>] [--force]` | Generate light and dark themes from a preset |
| `nimvello make:lang <locale>` | Add a language from `lang/en.json` |
| `nimvello make:module <name> --crud` | Generate a full CRUD module |
| `nimvello make:module <name> --offline` | Generate a CRUD module that works without a connection |
| `nimvello make:module <name> <field>:<type>... --crud` | Generate the module with these [fields](#fields) |
| `nimvello make:module <name> --form` | Add a form page to a module without `--crud` |
| `nimvello make:module <name> --crud --full` | Generate the module with a service and a data source as well |
| `nimvello make:notifications` | Generate a notifications page and badge over `NimvelloNotifications.notify`; installs `nimvello_notifications` |
| `nimvello install:push --fcm` | Add FCM push setup files |
| `nimvello install:push --local` | Add local notifications setup files |
| `nimvello install <package>` | Install a Nimvello plugin package: add the dependency, wire it into `Nimvello.boot()`, and run `pub get` |
| `nimvello doctor` | Check the `nimvello` dependency, `Nimvello.boot()` wiring, unwired installed plugins, the Linux runner and build tools, and the Flutter/Dart versions against the required baseline |

See [CLI Commands →](commands.md) for the full reference including package-level `flutter analyze` and `flutter test` commands.

---

## You're done with the core journey

Your app now has everything in place:

| Step | What you built |
|---|---|
| **1 — Boot** | `Nimvello.boot()` initializes all core services |
| **2 — Architecture** | Controller and repository wired by plain constructor injection |
| **3 — Auth** | Laravel Sanctum login, session state, safe logout |
| **4 — API Client** | Typed requests through repositories |
| **5 — Permissions** | UI gating by server-assigned roles |
| **6 — Notifications** | FCM push + in-app notification center |
| **7 — Scaffolding** | Generated modules following all conventions |

**Where to go next:**

- [CLI Commands →](commands.md) — full command reference
- [Framework / App Boundary →](framework-app-boundary.md) — decision rules for where code belongs
- [API Reference →](../api/) — generated Dart API docs
