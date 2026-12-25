# Toolchain baseline

Every Nimvello package, example, and generated app requires:

| Tool | Minimum | CI pin |
|---|---|---|
| Flutter | 3.47.0 | 3.50.1 (stable) |
| Dart | 3.13.0 | 3.14.0 (bundled with Flutter 3.50.1) |

```yaml title="pubspec.yaml"
environment:
  sdk: ^3.13.0
  flutter: '>=3.47.0' # Flutter packages and apps only
```

Pure Dart packages (`nimvello_cli`, `nimvello_lints`) declare only the `sdk` line.

CI also checks the minimum itself: `tool/check_minimum_flutter.sh` (with Flutter 3.47.0 on `PATH`) analyzes the packages and tests a generated app. One package is left out: `nimvello_desktop` does not resolve on 3.47.0, because its `nativeapi_flutter` dependency needs Dart 3.14.

`tool/generated_app_smoke.sh` runs on any supported SDK. It creates an app, runs every `make:*` command in it, then analyzes, tests and builds it for web.

Older Flutter and Dart versions are unsupported. There is no compatibility path: `pub get` refuses to resolve on an older SDK, and CI fails before running anything else.

## Local setup

```bash
flutter upgrade            # or install Flutter >=3.47.0 from flutter.dev
flutter --version          # Flutter 3.47.x • Dart 3.13.x
tool/check_baseline.sh     # verifies the SDKs and every pubspec.yaml
tool/pub_get_all.sh        # resolves every package and example
tool/check_docs.sh         # verifies docs against shipped code
```

`tool/check_baseline.sh` checks three things: the active Flutter/Dart versions, that every tracked `pubspec.yaml` declares the constraints above (the list comes from `git ls-files`, so new packages are covered automatically), and that no file imports a deprecated desktop `legacy.dart` library (`window_manager`, `tray_manager`, `screen_retriever`).

`tool/pub_get_all.sh` uses `--enforce-lockfile` wherever a `pubspec.lock` is committed (the examples and `nimvello_cli`), so a stale lockfile fails instead of being rewritten. After changing dependencies, refresh the lockfiles and commit them:

```bash
tool/pub_get_all.sh --upgrade-locks
```

In an app, `dart run nimvello_cli doctor` prints the required and detected Flutter/Dart versions and warns when either is below the baseline.

## Upgrading an app to this baseline

1. `flutter upgrade`, then confirm with `flutter --version`.
2. Set the `environment` block shown above in your `pubspec.yaml`.
3. `flutter pub upgrade --major-versions`, then `flutter analyze` and `flutter test`.
4. `dart run nimvello_cli doctor`.

Dart 3.13 reports `unawaited_return_in_try_block` when a future returned inside a `try` needs to be awaited.

## Dependency status

Refreshed on Flutter 3.47.9 / Dart 3.13.7 with `flutter pub outdated` / `dart pub outdated`. Direct dependencies moved to a new major line:

| Package | Dependency | From | To |
|---|---|---|---|
| `nimvello_media` | `file_picker` | ^8.0.0 | ^13.3.3 |
| `nimvello` | `flutter_secure_storage` | ^10.3.1 | ^11.2.0 |
| `nimvello_offline` | `connectivity_plus` | ^6.0.0 | ^7.3.2 |
| `nimvello_offline` | `flutter_secure_storage` | ^10.3.1 | ^11.2.0 |
| `nimvello_fcm` | `firebase_core` | ^3.6.0 | ^5.1.0 |
| `nimvello_fcm` | `firebase_messaging` | ^15.1.0 | ^17.0.1 |
| `nimvello_local_notifications` | `flutter_local_notifications` | ^18.0.0 | ^23.0.1 |
| `nimvello_local_notifications` | `flutter_timezone` | ^2.0.0 | ^5.1.1 |
| `nimvello_local_notifications` | `timezone` | ^0.9.0 | ^0.11.2 |
| examples | `cupertino_icons` | ^1.0.8 | ^2.0.0 |

Apps that depend on these plugins directly must move to the same lines, and should re-read each plugin's platform setup notes for the new major version.

`nimvello_desktop` uses the nativeapi-backed releases of `window_manager` and `tray_manager`. Never import their `legacy.dart` libraries.

### Analyzer plugin

`nimvello_lints` uses Dart's native analyzer plugin API. Enable it under the top-level `plugins` key in `analysis_options.yaml`. For setup and migration, see [the lint package README](https://github.com/md-riaz/nimvello/tree/main/packages/nimvello_lints).
