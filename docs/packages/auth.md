# nimvello_auth

`nimvello_auth` contains Nimvello's reusable auth service, auth settings, user contract and built-in user model, and the session types (`Session`, `SignInAttempt`, `SessionHandle`, see [Reading session state](../auth.md#reading-session-state)). The umbrella package re-exports these APIs, so existing `package:nimvello/nimvello.dart` imports continue to work.

`AuthDriver` is the seam for how an app signs in. `TokenApiAuthDriver` is the default; see [Custom drivers](../auth.md#custom-drivers) for others. `package:nimvello_auth/testing.dart` (or `package:nimvello/testing.dart`) has `FakeAuthDriver`.

`AuthService` stores one session record and a secret per session revision, see [What is stored](../auth.md#what-is-stored). `Nimvello.boot()` uses the defaults. Where you create the service yourself, `secretStore` takes a `SessionSecretStore` (`read`, `write`, `delete` by key) and `recordStore` a `SessionRecordStore` (`read`, `write` of one string that is replaced as a whole; `read` answers what is stored now, also when another isolate wrote it). Their defaults are the secure values and the preferences of `storage`, or a file for `StorageService` on Linux and Windows.

The package depends on `nimvello_http`, `nimvello_storage` and `path_provider`. Apps should normally continue to configure auth through `NimvelloConfig.auth` and initialize the service through `Nimvello.boot()`.

`logout()` answers a `CleanupResult` (`Clean` or `Pending`), see [When a cleanup does not finish](../auth.md#when-a-cleanup-does-not-finish).

`LogoutCoordinator` stays in the umbrella because its behavior coordinates `LifecycleRegistry` teardown with `NimvelloNav`. It implements the package's `LogoutHandler` seam (`run` for a logout, `leave` for a [replaced session](../auth.md#a-replaced-session), `clean` for the hooks alone), preserving participant ordering, remote logout failure handling, routing, and local storage cleanup.
