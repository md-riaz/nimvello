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
    final result = await run(
      () => Nimvello.auth.login({'email': email, 'password': password}),
    );
    if (result case Failed()) return; // already reported
    Nimvello.nav.offAll('/home');
  }
}
```

Signing in is for a guest. While somebody is signed in, `login()`, `signIn()` and `answer()` throw an `AlreadySignedInException` without calling the driver: call `logout()` first.

`run()` catches exceptions. It reports the failure through `Nimvello.feedback`, and a login form that shows it in place reads `controller.errorMessage` in an `Obx`. See [Controller state](architecture.md#controllers-own-their-own-rx-state).

## Reading session state

Once logged in, session state is available from anywhere:

```dart
Nimvello.auth.check;         // bool — true when authenticated
Nimvello.auth.user;          // AuthUser? — current user
Nimvello.auth.state;         // Rx<SessionState>
Nimvello.auth.session;       // Session: SignedOut, SignedIn or Ending
Nimvello.auth.attempt;       // SignInAttempt: NoAttempt, Attempting or Challenged
```

`session` and `attempt` say the same as `state` in types that carry what belongs to each case, and an `Obx` that reads them rebuilds:

```dart
switch (Nimvello.auth.session) {
  case SignedOut(:final reason): // the AuthEnd when the server ended it
  case SignedIn(:final handle): // this session
  case Ending(): // a logout runs
}
```

The service writes `currentUser` and `state`. Treat them as read only: `session` does not follow a value that you set.

A `SessionHandle` stands for one session. Use it for work that must not outlive the session that started it, such as writing what a request answered:

```dart
if (Nimvello.auth.session case SignedIn(:final handle)) {
  final invoices = await repository.invoices();
  await handle.commit(() => cache.save(invoices)); // false after a logout
}
```

`commit` runs the write only while that session is open, and a logout waits for it. Changes to the session run one after another, so the write must be short and must not await `logout`, `signIn`, `me` or another `commit`: they would wait for it.

`Nimvello.auth.user` carries the roles and permissions that power the [Permissions](permissions.md) system.

## Protect routes

An app from `nimvello new` builds its pages in `AppRouter.onGenerateRoute`, and [`nimvello make:auth`](scaffolding.md#scaffold-auth) guards them there:

```dart
_ when !Nimvello.auth.check => page(
  settings,
  create: AuthModule.loginController,
  builder: (controller) => LoginPage(controller: controller),
),
```

It guards every case below it, so a new route is protected unless you put it above. The login page stands in under the name of the route that was asked for, so after your own sign-in code use `Nimvello.nav.offAll`: `to` and `off` ignore the route that is already open.

`Nimvello.authOnly`, `guestOnly()` and `guard()` are `GetPage` middlewares. They run only in an app that declares its routes as `GetPage`s in a `GetMaterialApp`; `MaterialApp` never calls them. There, `Nimvello.authOnly` redirects guests to `/login`:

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

The credential is deleted and the app is signed out whatever the hooks do. `logout()` answers a [`CleanupResult`](#when-a-cleanup-does-not-finish) that says whether they cleared the user's data.

A logout cancels a sign-in that still runs or waits for an answer, see [Cancel a sign-in](#cancel-a-sign-in).

A logout waits for a write of the session that is under way. A login that starts while a logout runs waits for it, so the new session is not cleared. `logout()` while one runs gets the running future. A `logout()` that a logout hook makes, also while the hooks run for a sign-in or at start, is answered at once and cancels nothing: the run waits for the hook, so the answer can't wait for the run. It is `Pending` with the hooks recorded earlier, which can be none, and says only that the cleanup is not done. Don't sign in from a hook: that would wait for the run that waits for the hook.

**Never** call `Nimvello.storage.clearToken()` before the logout endpoint — the coordinator handles ordering.

### When the token expires

A request belongs to the session that is open when you make it. It is sent with that session's token, also when it is retried, and once that session has ended it isn't sent at all: it fails with `sessionEnded`.

The token is kept in memory. A 401 answer to a request that carried the current token reads the storage once more, in case a background isolate stored a newer one. That request still fails, and the next one carries the new token. Without a newer one the 401 ends the session: the same teardown runs without a call to the logout endpoint, and the app opens the login route. The route's arguments are a `SessionExpired` with the page that was open, so the login page can say what happened and continue there. The login page from `nimvello make:auth` does both.

`SessionExpired.from` is `null` for a page that was opened with arguments. They can hold data of the last user, and somebody else may sign in next. Put what a page needs in its path, for example `/posts/7`.

These don't end a session:

- a wrong password, because a guest's request carries no token
- a request with `userScoped: false`, or to another server
- a late answer to a request from an earlier session
- a 401 that an interceptor recovers from, for example by refreshing the token. Hand the new token to the session with the driver's `AuthSink.update`, which requests then carry
- a 401 while the token was replaced, by the driver or by another isolate
- an answer during `Nimvello.boot()`; the next request ends the session
- a request sent with `ApiHttpClient.dio` directly

Several requests that fail together end the session once, and `run()` doesn't report them. Their `ApiException.sessionEnded` is `true`.

The logout hooks run too. `nimvello_offline` keeps the writes that weren't sent yet: they are sent when the same user signs in again, and dropped when somebody else does. It compares `AuthService.userId`, which is `id` or `uuid` in the user's `toJson()`. For another key, set `AuthConfig(userIdExtractor: ...)`.

If your API answers 401 for other reasons, set `AuthConfig(endSessionOnUnauthorized: false)`.

### Refreshing the user

`Nimvello.auth.me()` loads the signed-in user anew and applies their feature flags. When the session ends while the server answers, or another user signs in, the late answer is dropped and `me()` returns `null`.

A session is restored at start when its record and secret are stored, see [What is stored](#what-is-stored). A session that the driver refuses to restore, or whose user can't be read, is ended: its secret is deleted and the app starts signed out.

### What is stored

| What | Where |
|---|---|
| One session record: phase, session id, user, expiry, whose data is on the device and which hooks have not cleared it | The preferences of the storage. With `StorageService` on Linux and Windows it is the file `nimvello_session.json` in the application support directory, replaced by renaming a complete temporary file over it |
| The secret, such as the token | Secure storage, under `nimvello.auth.secret.<session id>.<revision>.<random>` |

A secret is never overwritten. A new one gets a new key, the record is pointed at it, and then the old one is deleted, so a write that fails or hangs leaves the stored session as it was. A logout records that it runs, and why, before it ends anything. When the app is killed during it, the next start deletes the secret and runs the [logout hooks](#lifecycle-hooks) again, without navigation, and records the ones that don't finish. `sessionExpired` and `endReason` are as they were, so the hooks can tell an expired session from a logout.

A background isolate can use the same stores. The record is read again before it is written, so an isolate doesn't write over what another one stored since:

- a token that both refresh is stored under two keys, and the record points to the later one
- a token that the driver refreshes for a session that has ended is not stored
- ending a session that somebody else's sign-in replaced, by `logout()`, the driver or a 401, leaves it without touching what is stored, see [A replaced session](#a-replaced-session)

- a cleanup records nothing over a session that another one stored while the hooks ran; a sign-in then throws `AlreadySignedInException`

This is a check and then a write, not a lock: two isolates that change the session within the same moment can still overwrite each other.

The record is read with `NimvelloStorage.fetchString`, which leaves the cache of the other preferences as it is. An app that calls `SharedPreferences.setPrefix` passes the same `preferencesPrefix` to `StorageService`.

### A replaced session

An instance learns that its session was replaced when it ends it: on `logout()`, when the driver ends it, or on a 401. Until then it goes on as it was. It then

- cancels the requests of the user and signs the session out with the driver
- opens the logout redirect route, with `SessionExpired` arguments after a 401
- forgets what Nimvello holds of the user in memory: the user, permissions, the [feature flags](permissions.md#feature-flags) except those kept on logout, and the state of the notifications

No [logout hook](#lifecycle-hooks) and no feature disposer runs, and the device token is kept: the stored data belongs to the other session. What your app caches in memory for the whole app has to react to the session itself:

```dart
ever(Nimvello.auth.state, (_) {
  if (Nimvello.auth.session is SignedOut) cart.items.clear();
});
```

Clear only memory there. Stored data is what the logout hooks clear.

While the record can't be read, nothing is written over it. A `logout()` then signs out, runs the hooks and throws a `StorageException`, and a later start can restore the session.

The first start after an update moves the session that an earlier version stored, and deletes the old `velora.auth.*` keys. An app rolled back to an earlier version has to sign in again. When it did, the next start of this version takes the session of the earlier one if it is the same user's or no data was left. If it is somebody else's, the app starts signed out and the [logout hooks](#lifecycle-hooks) run before anybody signs in.

Code without `Nimvello.boot()`, such as a background isolate, reads the token with `AuthService.storedSecret(storage)`. It answers `null` when no session is stored and changes nothing:

```dart
final storage = await StorageService.initialize();
final token = await AuthService.storedSecret(storage);
```

A client of your own that you pass to `boot(api: ...)` takes `session: () => Nimvello.auth.requestSession()`, so that its requests carry the session's token and a 401 reaches the session.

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

Each participant has an `id`, which must be the same in every run and version of the app, and its methods must be safe to run again. Registering a second participant with an id that is taken throws an `ArgumentError`.

```dart
Get.find<LifecycleRegistry>().register(
  LogoutHook(id: 'drafts', onBeforeLogout: drafts.clear),
);
```

A logout waits 20 seconds for each hook, then goes on without it. What a hook throws, or a `TimeoutException`, goes to `LifecycleRegistry.onHookError`, which prints by default:

```dart
Get.find<LifecycleRegistry>().onHookError = (error, stack) {
  // send it to your crash reporter
};
```

### When a cleanup does not finish

A hook that throws or times out is pending. Its id is recorded with the [session](#what-is-stored), and `logout()` answers `Pending`:

```dart
switch (await Nimvello.logout()) {
  case Clean():
    break;
  case Pending(:final hooks):
    // What these hooks clear may still be on the device.
    report(hooks);
}
```

- A hook that timed out and succeeds later is removed from the record.
- The same user can sign in again.
- Somebody else's sign-in runs the logout hooks first, without navigation. While one stays pending, it throws a `CleanupPendingException` with the ids, and the new session is signed out on the server.
- `logout()` while signed out runs the hooks again too.
- A recorded id without a registered hook stays pending. When you rename or remove a hook, keep one registered under the old id until every install has run it.

A hook that always fails blocks switching accounts until the app fixes it or its data is wiped. A user without an id (see `AuthConfig.userIdExtractor`) can't be told from somebody else, so they are refused too.

The same rules apply when somebody else signs in while a user's data is still there without a logout, for example after a session that could not be restored.

### Dependency scopes

**Keep alive during logout:** `AuthService`, `ApiService`, `StorageService`, `NavigationService`, `LogoutCoordinator`, `PermissionService`.

**Dispose during logout:** notification service, tenant/profile services, feature services, repositories, data sources, and controllers.

## When secure storage is unavailable

The secret of the session is kept in the Keychain, the Keystore or, on Linux, a Secret Service such as GNOME Keyring. That can be missing, locked or unable to decrypt what it holds. Every operation of `StorageService` on it then throws a `SecureStorageException`, with the `operation` that failed and what the platform reported as `cause`. It never means that there is no value.

| When | What happens |
|---|---|
| The app starts | It boots signed out. The stored record and secret are left as they are, so a later start restores the session. No token is sent with requests meanwhile |
| Signing in | `login()` throws the exception, and the new session is signed out on the server. What was stored before stays |
| Logging out | The app is signed out and `logout()` throws, because the secret could not be deleted. It is not sent anymore, and a later start deletes it |
| Somebody else signs in while a user is still stored | The [logout hooks](#lifecycle-hooks) run first, without navigation, so that the app's data of the stored user is cleared. While a hook fails or times out, the sign-in throws a `CleanupPendingException` |
| The driver updates the session, for example with a new token | The change is not saved. Requests keep the token of before, so once the server refuses it the user has to sign in again |
| The store is locked while somebody is signed in | Requests are sent with the token in memory. After a 401 the store is read once more; while that fails, the session stays and `secureStorageError` says why |
| A request with `userScoped: false`, or without a session | It is sent without a token, and secure storage is not read |

`Nimvello.auth.secureStorageError` holds the last such failure, so a page can say why the user is signed out:

```dart
Obx(() {
  final error = Nimvello.auth.secureStorageError.value;
  if (error == null) return const SizedBox.shrink();
  return const Text('Unlock your keyring, then restart the app.');
});
```

There is no sign-in that lasts only as long as the app, and no plain text fallback unless you set `allowInsecureFallback`. A session that is only in memory could not replace one that is still stored, which would come back at the next start, possibly for another user.

On Linux, a locked keyring shows the system's unlock dialog, and the app waits for the answer before its first frame. A Linux app also needs [one line in its runner](packages/desktop.md#linux-and-windows), or it aborts instead of reporting the failure.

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

base class SipAuthDriver extends AuthDriver {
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
  Future<void> cancel(AuthSink sink) async => stack.cancelRegister();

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
| `cancel` | when a logout or another sign-in gives up on a `signIn`, an `answer` or a challenge. Let the running call complete |
| `signOut` | by a logout, and when the server ended the session (`revoke: false`). A logout waits 10 seconds for it. Also for a sign-in that was cancelled or couldn't be stored, so end only the session it gets |
| `fetchPrincipal` | by `me()` |
| `http` | `null`, the default, when the session has nothing to do with HTTP |

A driver extends `AuthDriver` and is declared `base`, `final` or `sealed`.

`AuthSession.secret` is kept in secure storage and only the driver reads it. With `http` `null` it is never added to a request and a 401 ends nothing. A driver whose secret is the bearer token of your API returns an `HttpAuth`, whose `endpoints` `nimvello_offline` never queues.

Such a driver sends its sign-in requests with `userScoped: false`, as `TokenApiAuthDriver` does, so that a wrong password doesn't end the current session and the request is never kept to be sent later. `nimvello_offline` also queues nothing that is sent while a sign-in runs, but that doesn't cover a request made at other times, for example in `resume`.

A driver without HTTP gets an `AuthSessionEndedException`, with the `AuthEnd` reason, when the server ends the session before the sign-in is done. One with an `HttpAuth` gets an `ApiException` with `sessionEnded`.

A driver that needs no `ApiClient` at boot can use `Nimvello.api` inside its methods.

### Connection status

A driver reports on its session through the `AuthSink` it receives:

- `link(connecting | connected | degraded)` sets `Nimvello.auth.link`. A degraded link never signs out or redirects.
- `update(session)` saves a new secret or user.
- `end(expired | rejected)` signs the user out, like an [expired token](#when-the-token-expires). `Nimvello.auth.endReason` says which.

A sink belongs to one session. After a logout, another sign-in or `Nimvello.reset()` it is ignored, so a late callback does no harm.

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

`answer()` takes only the challenge object that is waiting, and throws a `StateError` for any other: after a logout, a newer sign-in or `Nimvello.auth.cancelChallenge()`. Call that when the user leaves the code page. A wrong code leaves the challenge waiting.

### Cancel a sign-in

`logout()` and a newer `signIn()` cancel the sign-in that runs and the challenge that waits. The cancelled call throws an `AuthCancelledException`, which `run()` doesn't report, and `AuthDriver.cancel` is told. A session that the driver returns anyway is signed out. A session that is already being stored is past that: a `logout()` ends it, and a newer `signIn()` waits and then throws `AlreadySignedInException`.

A sign-in also fails when its session can't be stored. The driver then signs the new session out.

### Sign in again in the background

On iOS, secure storage can by default only be read while the device is unlocked. An app that is woken while locked, such as a softphone that registers again for an incoming call, needs its secret readable after the first unlock. Add `flutter_secure_storage` to the app and give `boot()` this storage:

```dart
WidgetsFlutterBinding.ensureInitialized();
final storage = await StorageService.initialize(
  secureStorage: const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  ),
);
await Nimvello.boot(
  config: config,
  storage: storage,
  authDriver: SipAuthDriver(stack),
);
```

The secret still can't be read between a restart and the first unlock. One that was stored before keeps its old protection until the session is updated or the user signs in again. Pass `tokenKey` too if your config sets `tokenStorageKey`, so that the token of an earlier version is found.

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

Nothing is stored. Requests carry no token unless you pass one: `Nimvello.actingAs(user, token: 'test-token')`.

---

**Next:** [4 — API Client →](api-client.md)
