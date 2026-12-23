## Unreleased

- **Breaking:** requires Flutter >=3.47.0 / Dart >=3.13.0.
- **Breaking:** `file_picker` ^13.3.3, `flutter_secure_storage` ^11.2.0.
- Texts from `lang/<locale>.json`: `NimvelloConfig.locales`, `'key'.trans()`, `Nimvello.setLocale()`, `Nimvello.locale`, `Nimvello.supportedLocales`, and `Nimvello.testBoot(locales:)`.
- The default messages of `NimvelloValidator` can be translated with keys such as `validation.required`. The `message` of `required`, `email`, and `confirmed` is now nullable.
- Removed the unused `equatable` and `intl` dependencies.
- Added `ApiRepository<T, ID>`, a repository for a REST resource that needs only an endpoint and a `fromJson`.
- `MediaService.pickMultiImage` awaits inside its `try`, so file-size read failures honour `rethrowErrors`.
- `Nimvello.boot()` uses a plugin that implements `PushAdapter` or `LocalNotificationAdapter` as the app's adapter.

## 0.0.1

- Initial release of the Nimvello runtime for Flutter with app bootstrap, sessions, HTTP, storage, permissions, and notifications.
