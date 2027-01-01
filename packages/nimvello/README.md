# Nimvello

Laravel-inspired productivity for Flutter apps — works with **any JSON API**.

Nimvello is a batteries-included DX framework that gives Flutter apps the same
convention-over-configuration feel that makes Laravel enjoyable on the backend.
It wires up auth, routing, storage, permissions, notifications, and HTTP
with sensible defaults — but every default is overridable.

---

## Features

- **Auth** — bearer-token login/logout with reactive session state, persistent
  storage, and safe concurrent-logout coordination
- **HTTP** — Dio-backed API service with automatic Bearer token injection,
  composable interceptors, retry logic, and normalised error handling
- **Response parsing** — configurable JSON envelope keys so you can match any
  backend's response shape, not just a specific one
- **Routing guards** — `Nimvello.authOnly` / `Nimvello.guestOnly()` middleware for `GetPage` routes
  shorthands for GetX routes; bring your own guard logic via `NimvelloRouteGuard`
- **Permissions** — reactive role/permission helpers backed by whatever your
  server returns in the user payload
- **Features** — runtime feature-flag toggling, permission-gated menu items,
  per-user scope flushing on logout
- **Notifications** — push (FCM or custom adapter), local, and in-app
  notification centre with a no-op adapter for dev/testing
- **Media attachments** — in the optional
  [nimvello_media](../../docs/packages/media.md) package
- **Feedback** — app-injected `FeedbackPresenter` for messages and confirmations, with `MaterialFeedbackPresenter` in `package:nimvello/material.dart` and `FakeFeedback` in `package:nimvello/testing.dart`
- **Storage** — `Nimvello.storage` is a `NimvelloStorage` over `SharedPreferences`
  and `FlutterSecureStorage`, with typed JSON helpers, generic `setSecure` /
  `getSecure` / `removeSecure` and `FakeStorage` in `package:nimvello/testing.dart`
- **Localization** — `lang/<locale>.json` texts, `'key'.trans()`, and
  `Nimvello.setLocale()` with the choice remembered
- **Forms** — `NimvelloFormController` and Laravel-style rules (`'required|email'`), with server errors under their fields
- **Responsive** — breakpoint helpers and layout utilities

---

## Getting started

```yaml
dependencies:
  nimvello:
    path: packages/nimvello   # for a checkout
```

For a hosted release, run `flutter pub add nimvello` from your app directory.

Boot Nimvello once in `main.dart` before `runApp`:

```dart
await Nimvello.boot(
  config: NimvelloConfig(
    appName: 'My App',
    apiBaseUrl: 'https://api.example.com',
    // Optional: replace the translated text of some failures.
    errorFormatter: (failure) =>
        failure is NetworkFailure ? 'You seem to be offline.' : null,
    auth: AuthConfig(
      loginEndpoint: '/auth/login',
      logoutEndpoint: '/auth/logout',
      meEndpoint: '/auth/me',
    ),
  ),
);
```

## Auth

```dart
// Any credential shape — email/password, username/OTP, SSO token, etc.
await Nimvello.login({'email': email, 'password': password});
await Nimvello.login({'username': username, 'otp': otp});

// Reactive state
Nimvello.auth.check;           // bool
Nimvello.auth.user;            // AuthUser?
Nimvello.auth.isAuthenticated; // RxBool

await Nimvello.logout();
```

Custom user models implement `Authenticatable` and are configured with
`AuthConfig.userParser`. Read them with `Nimvello.auth.userAs<MyUser>()`; `Nimvello.auth.user` is null when
the current user is not an `AuthUser`. The reactive `currentUser` retains the
custom model.

For tests, `await Nimvello.testBoot()` resets the service locator and uses
a `FakeStorage`, no-op feedback and disabled notifications by default. Pass
`config`, `locales`, `storage`, `feedback`, `nav`, `api` or `plugins` to customize it, and call
`await Nimvello.reset()` during teardown. `Nimvello.actingAs(user)` signs a user
in without a request. A controller's `errorMessage` is `null` until one of its
runs fails.

---

## Navigation

`Nimvello.nav` (`NimvelloNav`) opens pages by name with `to`, `off`, `offAll` and `back`, and reads the open page's `arguments` and `parameters`. It throws a `NavigationException` when no navigator is mounted. In tests, `FakeNav` from `package:nimvello/testing.dart` records the calls: `await Nimvello.testBoot(nav: FakeNav())`.

---

## Adapting to your API's response shape

Nimvello uses a `{success, data, message, errors}` envelope by default. Override
any key via `ResponseConfig`:

```dart
NimvelloConfig(
  apiBaseUrl: 'https://api.example.com',
  // Backend returns: {"ok": true, "payload": {...}, "error": "..."}
  response: ResponseConfig(
    successKey: 'ok',
    dataKey: 'payload',
    messageKey: 'error',
  ),
)
```

### Custom login response shape

If your API returns the token or user under different keys:

```dart
AuthConfig(
  tokenExtractor: (payload) => payload['jwt']?.toString(),
  userExtractor: (payload) => payload['account'] as Map<String, dynamic>?,
)
```

### Custom pagination shape

`PaginatedData.fromJson` accepts named key overrides:

```dart
// Django REST Framework: {"count": 73, "results": [...]}
PaginatedData.fromJson(
  json,
  parser,
  dataKey: 'results',
  metaKey: null,          // meta fields are top-level
  totalKey: 'count',
  currentPageKey: 'page',
  lastPageKey: 'total_pages',
  perPageKey: 'page_size',
)
```

---

## Route guards

These are `GetPage` middlewares, so they run only in a `GetMaterialApp`. An app from `nimvello new` uses a `MaterialApp`, where `nimvello make:auth` guards the routes in `AppRouter.onGenerateRoute`.

```dart
GetPage(
  name: '/dashboard',
  page: () => DashboardPage(),
  middlewares: Nimvello.authOnly,        // redirect unauthenticated users
),
GetPage(
  name: '/login',
  page: () => LoginPage(),
  middlewares: Nimvello.guestOnly(),     // redirect already-authenticated users
),
```

---

## HTTP interceptors

```dart
await Nimvello.boot(
  config: config,
  interceptors: [
    ApiLogInterceptor(),
    RetryInterceptor(maxAttempts: 3),
  ],
);
```

Implement `ApiInterceptor` for custom logic:

```dart
class MyInterceptor extends ApiInterceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.headers['X-App-Version'] = '1.0.0';
    handler.next(options);
  }
}
```

---

## File attachments

Install the optional [nimvello_media](../../docs/packages/media.md) package
with `nimvello install nimvello_media`. It has the pickers, the attachment state
and the `LaravelMediaAdapter`.

```dart
import 'package:nimvello_media/nimvello_media.dart';

class PostController extends NimvelloController with AttachmentsMixin {
  @override
  UploadAdapter get uploadAdapter => LaravelMediaAdapter(
    endpoint: '/api/uploads',
  );

  Future<void> submit() async {
    await uploadAll();
    await Nimvello.api.post('/posts', data: {
      'body': body.value,
      'attachment_ids': mediaIds,
    });
  }
}
```

---

## Typed config extensions

Attach your own configuration without untyped maps:

```dart
class AnalyticsConfig extends NimvelloConfigExtension {
  final String writeKey;
  const AnalyticsConfig({required this.writeKey});
}

final config = NimvelloConfig(
  appName: 'My App',
  apiBaseUrl: 'https://api.example.com',
  extensions: [const AnalyticsConfig(writeKey: 'abc123')],
);

// Access anywhere:
final analytics = Nimvello.config.extension<AnalyticsConfig>();
```
