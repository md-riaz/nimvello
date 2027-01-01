# nimvello_offline

Offline-first data layer for Nimvello apps: connectivity awareness, a write outbox in the app's database that sends on reconnect, and an optimistic offline-first repository over `nimvello_db`.

Wired as `Nimvello.boot(plugins: [NimvelloDbPlugin(), NimvelloOfflinePlugin()])`; `nimvello install nimvello_offline` does this for you.

Requires Flutter >=3.50.0 / Dart >=3.14.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/offline.md`](../../docs/packages/offline.md).
