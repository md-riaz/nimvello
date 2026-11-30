# velora_auth

`velora_auth` contains Velora's reusable auth service, auth settings, user contract and built-in user model, and session state enum. The umbrella package re-exports these APIs, so existing `package:velora/velora.dart` imports continue to work.

The package depends on `velora_http` and `velora_storage`. Apps should normally continue to configure auth through `VeloraConfig.auth` and initialize the service through `Velora.boot()`.

`LogoutCoordinator` stays in the umbrella because its behavior coordinates `VeloraLifecycleRegistry` teardown with `VeloraNav`. It implements the package's `VeloraLogoutHandler` seam, preserving participant ordering, remote logout failure handling, routing, and local storage cleanup.
