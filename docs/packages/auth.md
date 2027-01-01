# nimvello_auth

`nimvello_auth` contains Nimvello's reusable auth service, auth settings, user contract and built-in user model, and the session types (`Session`, `SignInAttempt`, `SessionHandle`, see [Reading session state](../auth.md#reading-session-state)). The umbrella package re-exports these APIs, so existing `package:nimvello/nimvello.dart` imports continue to work.

`AuthDriver` is the seam for how an app signs in. `TokenApiAuthDriver` is the default; see [Custom drivers](../auth.md#custom-drivers) for others. `package:nimvello_auth/testing.dart` (or `package:nimvello/testing.dart`) has `FakeAuthDriver`.

The package depends on `nimvello_http` and `nimvello_storage`. Apps should normally continue to configure auth through `NimvelloConfig.auth` and initialize the service through `Nimvello.boot()`.

`LogoutCoordinator` stays in the umbrella because its behavior coordinates `LifecycleRegistry` teardown with `NimvelloNav`. It implements the package's `LogoutHandler` seam, preserving participant ordering, remote logout failure handling, routing, and local storage cleanup.
