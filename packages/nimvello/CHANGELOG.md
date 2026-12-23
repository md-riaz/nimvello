## 0.1.0

First release on pub.dev.

- App bootstrap with `Nimvello.boot()`, plugins, and boot timing.
- Bearer-token login, sessions, permissions, and logout, with an automatic return to the login page when a token expires.
- `ApiRepository<T, ID>` and an API client for any JSON API, with mock APIs for development.
- Forms with Laravel-style rules that show the server's 422 messages under their fields.
- Texts from `lang/<locale>.json` and a language switch at runtime.
- Routing, secure and local storage, media, notifications, and feature flags.
- Requires Flutter >=3.47.0 / Dart >=3.13.0.
