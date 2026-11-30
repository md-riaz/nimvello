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
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final storage = await VeloraStorageService.initialize(
      tokenKey: 'my.app.token',
      // Pass the same FlutterSecureStorage configuration when customized.
    );
    final value = storage.get<String>('background-value');
    return true;
  });
}
```

The API returns a fresh service on each call; repeated or concurrent calls are
safe to await, but are not deduplicated into one service. SharedPreferences
maintains an isolate-local cache: changes made by another isolate may not be
visible to an already initialized service. This API does not provide cross-
isolate synchronization or atomic read-modify-write operations. Secure token
fallback remains disabled unless explicitly enabled.
