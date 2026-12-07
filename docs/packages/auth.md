# nimvello_auth

`nimvello_auth` contains Nimvello's reusable auth service, auth settings, user contract and built-in user model, and session state enum. The umbrella package re-exports these APIs, so existing `package:nimvello/nimvello.dart` imports continue to work.

The package depends on `nimvello_http` and `nimvello_storage`. Apps should normally continue to configure auth through `NimvelloConfig.auth` and initialize the service through `Nimvello.boot()`.

`LogoutCoordinator` stays in the umbrella because its behavior coordinates `NimvelloLifecycleRegistry` teardown with `NimvelloNav`. It implements the package's `NimvelloLogoutHandler` seam, preserving participant ordering, remote logout failure handling, routing, and local storage cleanup.
