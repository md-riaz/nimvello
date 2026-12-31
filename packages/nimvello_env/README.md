# nimvello_env

`.env` config and dev/staging/prod flavors for Nimvello apps, readable in `main()` before `Nimvello.boot()` runs.

It is a plain library, not a plugin. `nimvello install nimvello_env` adds the dependency; you declare your `.env` assets and call `await NimvelloEnv.load()` before `Nimvello.boot()`.

Requires Flutter >=3.50.0 / Dart >=3.14.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/env.md`](../../docs/packages/env.md).
