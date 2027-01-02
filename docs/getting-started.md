# 1 — Install & Boot

Starting from scratch? `nimvello new` does everything on this page for you: [build your first app](first-app.md).

**What you'll do:** Add Nimvello to your app, call `Nimvello.boot()` before `runApp`, and see how to build screens before your backend is ready.

---

## Add the dependency

Nimvello requires Flutter 3.50.0 or newer (Dart 3.14.0 or newer). See [Toolchain baseline](toolchain.md).

Nimvello is distributed as a git dependency while in developer preview:

```yaml title="pubspec.yaml"
dependencies:
  nimvello:
    git:
      url: https://github.com/md-riaz/nimvello
      path: packages/nimvello
```

```bash
flutter pub get
```

## Configure and boot

Call `Nimvello.boot()` in `main()` before `runApp`. Pass a `NimvelloConfig` with your app name and API base URL:

```dart title="lib/main.dart"
import 'package:flutter/material.dart';
import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Nimvello.boot(
    config: const NimvelloConfig(
      appName: 'My App',
      apiBaseUrl: 'https://api.example.com/api',
    ),
  );

  runApp(const MyApp());
}
```

`Nimvello.boot()` initializes storage, API client, auth, navigation, and permissions in the correct dependency order. Always `await` it before `runApp`.

## Build UI without a backend

`NimvelloConfig` has no `useMock` switch — Nimvello doesn't have a framework-level mock
mode. Instead, write a mock repository and choose it yourself in your module's
factory. This is an app-level convention, not something the framework does for you.

Given a generated `users` module (see [7 — Scaffold a Module](scaffolding.md)),
extend its repository and override the methods your screen needs, using
[`MockApi`](https://github.com/md-riaz/nimvello/blob/main/packages/nimvello_http/lib/src/mock_api_service.dart)
to fake network latency and responses:

```dart
import 'package:nimvello/nimvello.dart';

class MockUsersRepository extends UsersRepository {
  const MockUsersRepository();

  @override
  Future<List<UsersModel>> index() {
    return MockApi.ok(
      [
        {'id': 1, 'name': 'Ada Lovelace'},
        {'id': 2, 'name': 'Grace Hopper'},
      ],
      parser: (v) => (v as List)
          .map((e) => UsersModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
```

Then pick which repository your module factory wires up behind a compile-time
flag, the same way `nimvello make:module` wires the real one by constructor
injection:

```dart
const bool useMock = bool.fromEnvironment('USE_MOCK');

class UsersModule {
  const UsersModule._();

  static UsersController controller() => UsersController(
    useMock ? const MockUsersRepository() : const UsersRepository(),
  );
}
```

Run with `flutter run --dart-define=USE_MOCK=true` to build against fixture data
with no backend running — no config field to flip, just a repository your app
chooses. Methods you don't override still call the API. `MockApi.ok(data, delayMs: 120)` and `MockApi.fail(message: '...')`
simulate success and error responses with realistic latency.

## Available facades

After boot, all core services are accessible through `Nimvello.*` — no manual `Get.find()` required:

| Facade | Service | Purpose |
|---|---|---|
| `Nimvello.auth` | `AuthService` | Session, current user, token |
| `Nimvello.api` | `ApiClient` | HTTP client, request helpers |
| `Nimvello.nav` | `NimvelloNav` | Named routes, route arguments and parameters |
| `Nimvello.storage` | `NimvelloStorage` | Key-value persistence |
| `Nimvello.theme` | `NimvelloTheme` | Stored light, dark or system [theme mode](architecture.md#theme-mode) |
| `Nimvello.permission` | `PermissionService` | Role and permission checks of the signed-in user |
| `NimvelloNotifications.notify` | `NotificationService` | Push + in-app notifications, with [`nimvello_notifications`](packages/notifications.md) |

---

**Next:** [2 — Architecture →](architecture.md)
