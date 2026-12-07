# nimvello_env

`.env` config and dev/staging/prod flavors for Nimvello apps, readable in `main()` before `Nimvello.boot()` runs.

Wired as `Nimvello.boot(plugins: [NimvelloEnvPlugin()])`; `nimvello install nimvello_env` does this for you.

Requires Flutter >=3.47.0 / Dart >=3.13.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/env.md`](../../docs/packages/env.md).
