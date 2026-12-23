## Unreleased

- **Breaking:** the package and executable are now `nimvello_cli` and `nimvello`.
- **Breaking:** requires Dart >=3.13.0; generated apps require Flutter >=3.47.0 / Dart >=3.13.0.
- **Breaking:** `new` runs `flutter create` for Android, iOS, and web, then `flutter pub get`. Pass `--no-platforms --no-pub-get` for the app files only.
- `new` uses the Git repository that the CLI was activated from, so an app needs no checkout.
- `make:auth` registers the login route, guards the other routes, and adds logout and tests. `--sanctum` is optional, existing files are kept, and the form has no sample credentials. After an expired session it says so and returns to the page that was open, unless that page was opened with arguments.
- `make:module` writes fewer files: a CRUD module is a module file with its routes, a model, a repository, a controller, and index, show, and form pages. The service and data source, which only passed calls on, are left out. `--full` writes them as before, and modules made before keep their layout.
- `make:module` takes fields, such as `name amount:number note:text:nullable`, for a module with `--crud` or `--offline`.
- `new` writes `lang/en.json` with the texts of the dashboard, and `make:lang <locale>` adds a language.
- `new` with `macos` in `--platforms` lets the app reach the network, which Flutter's macOS template doesn't.
- `doctor` prints required and detected Flutter/Dart versions and warns when either is missing or below the baseline.
- `install` wires `nimvello_fcm` and `nimvello_local_notifications` into `plugins: [...]`.

## 0.0.1

- Initial CLI release with the `velora` executable, app and feature scaffolding, package installation, and component lookup.
