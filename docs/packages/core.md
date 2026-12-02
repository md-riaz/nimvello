# velora_core

Shared plugin, configuration extension, and logout lifecycle contracts for
Velora packages. The Velora umbrella re-exports these APIs and provides the
composed application configuration and HTTP interceptor integration.

Plugins implement `VeloraPlugin` and register services through
`VeloraContext`. Logout participants implement `VeloraLogoutAware` and
register with `VeloraLifecycleRegistry`.
