# nimvello_core

Shared plugin, configuration extension, and logout lifecycle contracts for
Nimvello packages. The Nimvello umbrella re-exports these APIs and provides the
composed application configuration and HTTP interceptor integration.

Plugins implement `NimvelloPlugin` and register services through
`NimvelloContext`. Logout participants implement `NimvelloLogoutAware` and
register with `NimvelloLifecycleRegistry`.
