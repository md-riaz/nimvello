# velora_storage

Storage primitives used by Velora: `VeloraTokenStore` for auth token access,
`VeloraStorageService` for secure token and preferences storage, and
`InMemoryStorage` for volatile use in tests. Initialize the persistent service
with `await VeloraStorageService().init()` before use. Secure token storage
fails closed by default; set `allowInsecureFallback: true` only when plaintext
fallback is acceptable.

## Background isolates

A Workmanager callback runs in its own isolate. Initialize storage there with
`VeloraStorageService.initialize`, passing the same `tokenKey`, secure-storage
configuration, and fallback choice as the foreground app. Do not use
`Velora.storage` or expect Get registrations from `Velora.boot()` in that
isolate:

```dart
import 'package:velora_storage/velora_storage.dart';
import 'package:workmanager/workmanager.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final storage = await VeloraStorageService.initialize(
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

Pass `secureStorage` to both `VeloraStorageService` and
`VeloraStorageService.initialize`. These tokens remain unavailable before the
first unlock after restart, and storage errors still fail closed; insecure
fallback is not enabled. Choose this accessibility only when the job needs it.

The API returns a fresh service on each call; repeated or concurrent calls are
safe to await, but are not deduplicated into one service. SharedPreferences
maintains an isolate-local cache: changes made by another isolate may not be
visible to an already initialized service. This API does not provide cross-
isolate synchronization or atomic read-modify-write operations. Secure token
fallback remains disabled unless explicitly enabled.
