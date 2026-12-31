# nimvello_env

**What you'll do:** Install `nimvello_env`, load `.env` assets before `Nimvello.boot()`, build per-flavor config (dev/staging/prod) from it, and read typed values anywhere in your app.

---

## What it does

`nimvello_env` is a Laravel-style environment/config facade for Nimvello apps: `.env`-style asset files, parsed into typed values, with a base + flavor merge convention. It is a plain library, not a [Nimvello plugin](../plugins.md): nothing goes into `Nimvello.boot()`.

- **`NimvelloEnv`** — a plain static holder. `NimvelloEnv.load()` can run directly in `main()`, *before* `Nimvello.boot()`, so its values are available to build `NimvelloConfig` itself (e.g. `apiBaseUrl: NimvelloEnv.require('API_BASE_URL')`).
- **`Environment`** — the `dev` / `staging` / `prod` enum, resolved from the `NIMVELLO_ENV` compile-time define (`--dart-define=NIMVELLO_ENV=staging`), defaulting to `dev`.

It also ships a small, dependency-free `.env` parser supporting comments, `export KEY=VALUE`, and single/double-quoted values (with backslash escapes inside double quotes).

## Install

```yaml
dependencies:
  nimvello_env:
    path: packages/nimvello_env # or the pub.dev version once published
```

Or let the CLI do it:

```bash
nimvello install nimvello_env
```

This adds the dependency and prints the remaining steps. It doesn't change `lib/main.dart`:

1. Create your env files under `assets/env/`: a shared base `assets/env/.env`, plus optional per-flavor overrides — `assets/env/.env.staging` for staging, and for dev/prod either the long form (`assets/env/.env.development`, `assets/env/.env.production` — recommended) or the short form (`assets/env/.env.dev`, `assets/env/.env.prod`) is accepted (see [Missing files](#missing-files)).
2. Declare that directory as a Flutter asset in `pubspec.yaml`:

   ```yaml
   flutter:
     assets:
       - assets/env/
   ```
3. Call `await NimvelloEnv.load()` in `main()`, after `WidgetsFlutterBinding.ensureInitialized()` and before `Nimvello.boot()` (see [Boot](#boot)).
4. Select the active flavor at build/run time:

   ```bash
   flutter run --dart-define=NIMVELLO_ENV=staging
   ```

   Accepted values are `dev` (the default), `staging`, and `prod` — see `Environment.parse` for aliases like `development`/`production`.

## Boot

The important detail: **`NimvelloEnv.load()` runs *before* `Nimvello.boot()`**, so its values are available while building `NimvelloConfig` itself:

```dart
import 'package:flutter/material.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_env/nimvello_env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NimvelloEnv.load();

  await Nimvello.boot(
    config: NimvelloConfig(
      appName: 'My App',
      apiBaseUrl: NimvelloEnv.require('API_BASE_URL'),
    ),
  );
}
```

Nothing loads the files for you. Without the `load()` call, `get` returns `null` and `require` throws a `StateError`.

### Missing files

`load()` without `asset:` skips a base or flavor file that it can't read. With neither file, it completes with no values and doesn't throw. It can't read assets before `WidgetsFlutterBinding.ensureInitialized()`, and that is silent too. Check the keys your app needs with `require`.

`load(asset: 'assets/env/custom.env')` reads only that file, and throws when it is missing.

## Usage

Read values anywhere via the static facade — no injection required:

```dart
import 'package:nimvello_env/nimvello_env.dart';

final apiKey = NimvelloEnv.get('ANALYTICS_KEY');            // String?, null if absent
final region = NimvelloEnv.get('REGION', fallback: 'us');   // String, with a default
final secret = NimvelloEnv.require('API_BASE_URL');         // throws StateError if missing/empty

final debugMode = NimvelloEnv.getBool('DEBUG_MODE');        // true/1/yes/on (case-insensitive)
final retries = NimvelloEnv.getInt('MAX_RETRIES', fallback: 3);
final threshold = NimvelloEnv.getDouble('SYNC_THRESHOLD');

if (NimvelloEnv.has('SENTRY_DSN')) { /* ... */ }
```

Pick a value per flavor without a manual `switch` on `NimvelloEnv.current`:

```dart
final apiBaseUrl = NimvelloEnv.pick(
  dev: 'http://localhost:8000/api',
  staging: 'https://staging.example.com/api',
  prod: 'https://api.example.com/api',
);
```

`pick` (and `pickFor`) fall back to `dev` when `staging`/`prod` isn't supplied — so you only need to override the flavors that actually differ.

## Flavors

`NimvelloEnv.current` resolves `Environment` from `--dart-define=NIMVELLO_ENV=...`, defaulting to `dev` (calling `NimvelloEnv.load(environment: ...)` or `loadFromString(..., environment: ...)` with an explicit environment updates `current` to match, so `pick`/`isDev`/`isStaging`/`isProd` reflect the loaded config). `NimvelloEnv.load()` merges two files, in order:

1. `assets/env/.env` — the shared base, loaded first (if present).
2. A flavor-specific override for the current flavor, whose keys win over the base file's. Both a long and short filename are accepted per flavor — the loader tries them in order and loads only the first that exists:
   - `dev` → `assets/env/.env.dev`, then `assets/env/.env.development`
   - `staging` → `assets/env/.env.staging`, then `assets/env/.env.stag`
   - `prod` → `assets/env/.env.prod`, then `assets/env/.env.production`

   The long form (`.env.development` / `.env.production`) is recommended for clarity.

```dotenv title="assets/env/.env"
APP_NAME=My App
API_BASE_URL=http://localhost:8000/api
```

```dotenv title="assets/env/.env.production"
API_BASE_URL=https://api.example.com/api
```

Running with `--dart-define=NIMVELLO_ENV=prod` yields `APP_NAME=My App` (from the base) and `API_BASE_URL=https://api.example.com/api` (overridden by the flavor file — `.env.production` is tried after `.env.prod`, so it's picked up even though it's not the shortest match for the `prod` flavor name).

## Security note

`.env` files loaded through `nimvello_env` are bundled into the app as Flutter assets — they ship inside the APK/IPA and can be extracted by anyone with the installed binary. Use `.env` for **configuration and flavor switching** (API base URLs, feature flags, environment labels), **never for secrets** (API keys with real privileges, private credentials). Ship real secrets from your backend, a secrets manager, or platform-level secure storage instead.

## Testing without assets

`NimvelloEnv` never requires a running Flutter asset bundle in tests — load values directly:

```dart
setUp(() {
  NimvelloEnv.reset(); // clear state left over from a previous test
});

test('reads a required key', () {
  NimvelloEnv.loadFromString('''
API_BASE_URL=https://api.example.com/api
DEBUG_MODE=true
''');

  expect(NimvelloEnv.require('API_BASE_URL'), 'https://api.example.com/api');
  expect(NimvelloEnv.getBool('DEBUG_MODE'), isTrue);
});

test('reads from a pre-built map', () {
  NimvelloEnv.loadFromMap({'REGION': 'eu'});
  expect(NimvelloEnv.get('REGION'), 'eu');
});
```

If you need to exercise the real asset-loading path (`NimvelloEnv.load()`), inject a fake `AssetBundle` — `NimvelloEnv.load(bundle: myFakeBundle)` accepts one for exactly this.

---

**See also:** [Scaffolding →](../scaffolding.md) for how `nimvello install` adds a package.
