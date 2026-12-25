# 3 — Auth

**What you'll do:** Wire a login screen to `Nimvello.auth`, protect routes with a guard, read session state anywhere in the app, and implement safe logout.

---

## Generate it

In an app made with `nimvello new`, one command adds the login page, its route, a guard for every other route, and logout:

```sh
nimvello make:auth
```

See [Scaffold auth](scaffolding.md#scaffold-auth) for what it writes. The rest of this page explains the parts, for apps that wire them by hand.

## Configure auth endpoints

`AuthService` owns the session: who is signed in, what is stored of it, and how it ends. How to sign in is an `AuthDriver`. The default one, `TokenApiAuthDriver`, works with any bearer-token API; this page describes it until [Custom drivers](#custom-drivers). Override the defaults in `NimvelloConfig` if your API's routes differ:

```dart
await Nimvello.boot(
  config: const NimvelloConfig(
    appName: 'My App',
    apiBaseUrl: 'https://api.example.com/api',
    auth: AuthConfig(
      loginEndpoint: '/auth/login',    // default
      logoutEndpoint: '/auth/logout',  // default
      meEndpoint: '/auth/me',          // default
    ),
  ),
);
```

The defaults fit a standard Laravel Sanctum setup. Any API that answers the login with a token works; `tokenExtractor` and `userExtractor` read a response with other keys.

## Login

Pass credentials to `Nimvello.auth.login()`. It POSTs to your login endpoint, and stores the token and the user from the response:

```dart
class LoginController extends NimvelloController {
  Future<void> submit(String email, String password) async {
    await run(() async {
      await Nimvello.auth.login({'email': email, 'password': password});
    });
    if (error.value.isNotEmpty) return; // UI shows error.value reactively
    Nimvello.nav.offAll('/home');
  }
}
```

`run()` catches exceptions and writes them to `error.value` — your login form reads `controller.error` reactively and displays the message without any try/catch in the controller.

## Reading session state

Once logged in, session state is available from anywhere:

```dart
Nimvello.auth.check;         // bool — true when authenticated
Nimvello.auth.user;          // AuthUser? — current user
Nimvello.auth.state;         // Rx<SessionState>
```

`Nimvello.auth.user` carries the roles and permissions that power the [Permissions](permissions.md) system.

## Protect routes

With `GetPage` routes, `Nimvello.authOnly` redirects guests to `/login`:

```dart
GetPage(
  name: '/home',
  page: () => const HomePage(),
  middlewares: Nimvello.authOnly,
),
```

## Logout

Logout is a lifecycle transaction, not a plain token clear. Call `Nimvello.auth.logout()` — it delegates to `LogoutCoordinator` which enforces a safe teardown order:

```dart
await Nimvello.auth.logout();
```

The coordinator runs in order:

1. Locks logout — double taps are idempotent.
2. Sets `SessionState.loggingOut`.
3. Stops event sources: sockets, notification streams, timers, background sync.
4. Calls the logout endpoint **while the token still exists**.
5. Continues local teardown when the remote call fails or takes longer than 10 seconds.
6. Navigates to `/login` (or your configured unauthenticated route).
7. Waits one Flutter frame so mounted widgets can dispose.
8. Clears token, user, permissions, and private user cache.
9. Disposes user-scope and feature-scope dependencies.

A login that starts while a logout runs waits for it, so the new session is not cleared. Don't sign in from a logout hook: the login would wait for the logout that runs the hook.

**Never** call `Nimvello.storage.clearToken()` before the logout endpoint — the coordinator handles ordering.

### When the token expires

A 401 answer to a request that carried the current token ends the session: the same teardown runs without a call to the logout endpoint, and the app opens the login route. The route's arguments are a `SessionExpired` with the page that was open, so the login page can say what happened and continue there. The login page from `nimvello make:auth` does both.

`SessionExpired.from` is `null` for a page that was opened with arguments. They can hold data of the last user, and somebody else may sign in next. Put what a page needs in its path, for example `/posts/7`.

These don't end a session:

- a wrong password, because a guest's request carries no token
- a request with `userScoped: false`, or to another server
- a late answer to a request from an earlier session
- a 401 that an interceptor recovers from, for example by refreshing the token
- an answer during `Nimvello.boot()`; the next request ends the session
- a request sent with `Nimvello.api.dio` directly

Several requests that fail together end the session once, and `run()` doesn't report them. Their `ApiException.sessionEnded` is `true`.

The logout hooks run too. `nimvello_offline` keeps the writes that weren't sent yet: they are sent when the same user signs in again, and dropped when somebody else does. It compares `AuthService.userId`, which is `id` or `uuid` in the user's `toJson()`. For another key, set `AuthConfig(userIdExtractor: ...)`.

If your API answers 401 for other reasons, set `AuthConfig(endSessionOnUnauthorized: false)`.

### Refreshing the user

`Nimvello.auth.me()` loads the signed-in user anew and applies their feature flags. When the session ends while the server answers, or another user signs in, the late answer is dropped and `me()` returns `null`.

A session is restored at start when both the token and the user are stored. A token without its user is deleted: an iOS keychain can keep it over a reinstall.

### Session states

```dart
enum SessionState {
  guest,          // no session
  authenticating, // login in flight
  authenticated,  // active session
  loggingOut,     // teardown in progress
}
```

Route guards must redirect during `loggingOut` without reading partially-cleared state. `AuthService.check` only returns `true` in the `authenticated` state.

### Lifecycle hooks

Services that need to clean up user data implement logout-aware hooks:

```dart
// beforeLogout — stop listeners, cancel requests
// afterLogoutNavigation — work that needs UI gone first
// onLogoutDispose — clear private user data before DI disposal
```

A logout waits 20 seconds for each hook, then goes on without it. What a hook throws, or a `TimeoutException`, goes to `LifecycleRegistry.onHookError`, which prints by default:

```dart
Get.find<LifecycleRegistry>().onHookError = (error, stack) {
  // send it to your crash reporter
};
```

### Dependency scopes

**Keep alive during logout:** `AuthService`, `ApiService`, `StorageService`, `NavigationService`, `LogoutCoordinator`, `PermissionService`.

**Dispose during logout:** notification service, tenant/profile services, feature services, repositories, data sources, and controllers.

## Custom drivers

An app that doesn't sign in to a token API passes its own `AuthDriver`. A softphone, for example, is signed in when its SIP registrar accepts a `REGISTER`: digest authentication, no HTTP login and no token, and the registration can drop, lapse or be refused later.

```dart
await Nimvello.boot(
  config: const NimvelloConfig(
    appName: 'Phone',
    notifications: NotificationConfig(enabled: false), // they load over HTTP
  ),
  authDriver: SipAuthDriver(stack),
);

await Nimvello.login(SipCredentials('sip:ada@pbx.example.com', password));
```

`apiBaseUrl` can be left out. Guards, logout, permissions and lifecycle hooks work as with the default driver.

The driver, with `stack` standing for your SIP library:

```dart
class SipAccount with NoAccessControl { // no roles, permissions or features
  SipAccount(this.address);

  final String address;

  @override
  Map<String, dynamic> toJson() => {'id': address};
}

class SipAuthDriver extends AuthDriver {
  SipAuthDriver(this.stack);

  final SipStack stack;

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      SipAccount(json['id'] as String);

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    final SipCredentials(:address, :password) = credentials as SipCredentials;
    _listen(sink);
    final answer = await stack.register(address, password);
    if (answer != SipState.registered) {
      throw StateError('Registration failed: ${answer.name}.');
    }
    return AuthSuccess(
      AuthSession(principal: SipAccount(address), secret: password),
    );
  }

  @override
  Future<AuthSession?> restore(AuthSession saved) async =>
      saved.secret == null ? null : saved;

  @override
  Future<void> resume(AuthSession session, AuthSink sink) async {
    _listen(sink);
    final account = session.principal as SipAccount;
    await stack.register(account.address, session.secret!);
  }

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) async {
    stack.onState = null;
    if (revoke) await stack.unregister();
  }

  void _listen(AuthSink sink) {
    stack.onState = (state) => switch (state) {
      SipState.registering => sink.link(AuthLink.connecting),
      SipState.registered => sink.link(AuthLink.connected),
      // A lapsed or unanswered registration is tried again by the stack.
      SipState.unreachable => sink.link(AuthLink.degraded),
      SipState.forbidden => sink.end(AuthEnd.rejected),
    };
  }
}
```

| Member | Called |
|---|---|
| `parsePrincipal` | to read the stored user |
| `signIn` | by `login()` and `signIn()`, with any object as credentials |
| `answer` | by `answer()`, for a [second step](#more-than-one-step) |
| `restore` | during boot. It must be quick and needs no network. `null` ends the session |
| `resume` | after boot, for a restored session. Nothing waits for it |
| `signOut` | by a logout, and when the server ended the session (`revoke: false`). A logout waits 10 seconds for it |
| `fetchPrincipal` | by `me()` |
| `http` | `null`, the default, when the session has nothing to do with HTTP |

`AuthSession.secret` is kept in secure storage and only the driver reads it. With `http` `null` it is never added to a request and a 401 ends nothing. A driver whose secret is the bearer token of your API returns an `HttpAuth`, whose `endpoints` `nimvello_offline` never queues.

A driver that needs no `ApiHttpClient` at boot can use `Nimvello.api` inside its methods.

### Connection status

A driver reports on its session through the `AuthSink` it receives:

- `link(connecting | connected | degraded)` sets `Nimvello.auth.link`. A degraded link never signs out or redirects.
- `update(session)` saves a new secret or user.
- `end(expired | rejected)` signs the user out, like an [expired token](#when-the-token-expires). `Nimvello.auth.endReason` says which.

A sink belongs to one session. After a logout or another sign-in it is ignored, so a late callback does no harm.

`Nimvello.auth.status` holds `state` and `link` together, and `statusStream` its changes. `link` is `null` without a session and for a driver that doesn't report it, like the default one:

```dart
Obx(() => Text(
  Nimvello.auth.link.value == AuthLink.degraded ? 'Reconnecting' : 'Online',
));
```

### More than one step

A driver that needs more than the credentials, such as a one-time code, answers `AuthChallenged`. `login()` then throws an `AuthChallengeException`; `signIn()` returns the result instead:

```dart
switch (await Nimvello.auth.signIn(credentials)) {
  case AuthSuccess():
    Nimvello.nav.offAll('/home');
  case AuthChallenged(:final challenge):
    final code = await askForCode(challenge);
    await Nimvello.auth.answer(challenge, code);
}
```

### Test a sign-in

`FakeAuthDriver` is a driver without a server. It records its calls and keeps the latest sink:

```dart
import 'package:nimvello/testing.dart';

final driver = FakeAuthDriver();
await Nimvello.testBoot(authDriver: driver);
await Nimvello.login('any credentials');

driver.sink!.link(AuthLink.degraded);
expect(Nimvello.auth.check, isTrue);
```

## Test as a user

`Nimvello.actingAs` signs a user in without a request, like Laravel's helper of the same name. It works after `Nimvello.testBoot()` and throws in a real app:

```dart
await Nimvello.testBoot();
Nimvello.actingAs(
  const AuthUser(id: 1, name: 'Ada', roles: ['admin'], permissions: ['posts.edit']),
);
```

---

**Next:** [4 — API Client →](api-client.md)
