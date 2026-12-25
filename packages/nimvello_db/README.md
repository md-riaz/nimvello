# nimvello_db

Reactive local database for Nimvello apps, built on drift: native and web (WASM SQLite), an Eloquent-style query API, and `watch*` reactive reads.

Wired as `Nimvello.boot(plugins: [NimvelloDbPlugin(location: DbLocation.applicationSupport)])`; `nimvello install nimvello_db` does this for you. Web needs two static assets — see the docs page.

Requires Flutter >=3.50.0 / Dart >=3.14.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/db.md`](../../docs/packages/db.md).
