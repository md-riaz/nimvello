# nimvello_auth

Domain-agnostic authentication and session state for Nimvello. The `nimvello` umbrella composes this package with its configured API client and logout lifecycle coordinator.

How an app signs in is an `AuthDriver`: a bearer-token API by default, or your own, such as a SIP registration.

See [the auth package guide](../../docs/packages/auth.md).
