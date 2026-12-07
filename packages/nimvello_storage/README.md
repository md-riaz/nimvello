# nimvello_storage

Storage primitives used by Nimvello: `NimvelloTokenStore` for auth token access,
`NimvelloStorageService` for secure token and preferences storage, and
`InMemoryStorage` for volatile use in tests. Initialize the persistent service
with `await NimvelloStorageService().init()` before use. Secure token storage
fails closed by default; set `allowInsecureFallback: true` only when plaintext
fallback is acceptable.

## Background isolates

A Workmanager callback runs in its own isolate. Initialize storage there with
`NimvelloStorageService.initialize`, passing the same `tokenKey`, secure-storage
configuration, and fallback choice as the foreground app. Do not use
`Nimvello.storage` or expect Get registrations from `Nimvello.boot()` in that
isolate:

```dart
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:workmanager/workmanager.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final storage = await NimvelloStorageService.initialize(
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
If you opted into plaintext secure-storage fallback, reload before reading
values written by the other isolate through that fallback.

On Android, Nimvello uses the legacy `SharedPreferences` file and key prefix.
Use `NimvelloStorageService` on both sides for shared keys. The default Android
`SharedPreferencesAsync` backend is DataStore and reads a separate store.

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

Pass `secureStorage` to both `NimvelloStorageService` and
`NimvelloStorageService.initialize`. These tokens remain unavailable before the
first unlock after restart, and storage errors still fail closed; insecure
fallback is not enabled. Choose this accessibility only when the job needs it.

Each call to `initialize()` returns a separate service. Repeated and concurrent
calls are safe to await. Services in the same isolate share the plugin's cache.
