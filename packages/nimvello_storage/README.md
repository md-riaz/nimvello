# nimvello_storage

Storage used by Nimvello. `NimvelloStorage` is the contract for preferences,
secure values and the auth token, and `Nimvello.storage` returns it. It extends
`TokenStore`, the part that auth and HTTP need. `StorageService` is the
implementation on the device; `Nimvello.boot` creates one, or takes your own
with `storage:`. Outside the facade, create one with
`await StorageService.initialize()`. Secure token storage fails closed by
default; set `allowInsecureFallback: true` only when plaintext fallback is
acceptable.

A class takes the contract in its constructor:

```dart
class ThemeSettings {
  ThemeSettings(this._storage);

  final NimvelloStorage _storage;
}
```

## Failures

| What failed | Exception |
|---|---|
| The preferences could not be opened (`init`, `initialize`) | `StorageException` |
| A preference could not be written, removed, cleared, reloaded or fetched, also when the platform only answered `false` | `StorageException` |
| `getJson` found something that is no JSON object | `StorageException` |
| The secure storage could not be used | `SecureStorageException` |

`null` means that nothing is stored. After a failed write, call `reload()`
before trusting `get`.

`clear()` removes the preferences. Secure values and the token stay, also those
that `allowInsecureFallback` keeps in the preferences.

## Tests

`FakeStorage` keeps everything in memory, and `Nimvello.testBoot()` uses one
unless you pass `storage:`. It is exported by
`package:nimvello_storage/testing.dart` and `package:nimvello/testing.dart`.
Set `failure` or `secureFailure` to make it fail:

```dart
final storage = FakeStorage();
await Nimvello.testBoot(storage: storage);
storage.secureFailure = 'locked keyring';
```

## Background isolates

A Workmanager callback runs in its own isolate. Initialize storage there with
`StorageService.initialize`, passing the same `tokenKey`, secure-storage
configuration, and fallback choice as the foreground app. Do not use
`Nimvello.storage` or expect Get registrations from `Nimvello.boot()` in that
isolate:

```dart
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:workmanager/workmanager.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final storage = await StorageService.initialize(
      tokenKey: 'my.app.token',
      // Pass the same FlutterSecureStorage configuration when customized.
    );
    await storage.set('last-background-task', task);
    return true;
  });
}
```

In the app's normal startup, initialize Flutter bindings before calling
`Workmanager().initialize(callbackDispatcher)`.

The foreground and Workmanager isolates in the same process use the same
preferences store. Await the write in the writer and call `reload()` on the
reader before reading. For example, after the callback above completes, the
foreground can read its result without rebooting Nimvello.

```dart
await Nimvello.storage.reload();
final lastTask = Nimvello.storage.get<String>('last-background-task');
```

Do the same inside the callback before reading foreground-written preferences
when you need a fresh snapshot. `get` and `getJson` read synchronously from that
snapshot, and `reload()` provides no atomic read-modify-write guarantee.

`reload()` replaces the whole cache, so a write that is still on its way can
disappear from `get`. To read one string that another isolate shares, use
`fetchString`, which leaves the cache as it is:

```dart
final cursor = await storage.fetchString('sync.cursor');
```

An app that calls `SharedPreferences.setPrefix` passes the same
`preferencesPrefix` to `StorageService`.
If you opted into plaintext secure-storage fallback, reload before reading
values written by the other isolate through that fallback.

On Android, Nimvello uses the legacy `SharedPreferences` file and key prefix.
Use `StorageService` on both sides for shared keys. The default Android
`SharedPreferencesAsync` backend is DataStore and reads a separate store.

With `nimvello_auth`, the token of the session is not in the token slot of
`getToken()`. Read it with `AuthService.storedSecret(storage)`, see
[What is stored](../../docs/auth.md#what-is-stored).

The example only uses preferences, so it needs no custom Keychain options. By
default, Apple secure tokens use `unlocked_this_device` and cannot be read while
the device is locked. If an authenticated job must read a token while locked
after the first unlock following a restart, configure secure storage with
`KeychainAccessibility.first_unlock_this_device` in both foreground and
background isolates:

```dart
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const secureStorage = FlutterSecureStorage(
  iOptions: IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
  mOptions: MacOsOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  ),
);
```

Pass `secureStorage` to both `StorageService` and
`StorageService.initialize`. These tokens remain unavailable before the
first unlock after restart, and storage errors still fail closed; insecure
fallback is not enabled. Choose this accessibility only when the job needs it.

Each call to `initialize()` returns a separate service. Repeated and concurrent
calls are safe to await. Services in the same isolate share the plugin's cache.
