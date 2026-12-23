# AGENTS.md

<!-- nimvello:agents:start -->
## Nimvello

This app uses Nimvello. Look things up from the installed version instead of guessing:

- `dart run nimvello_cli search <query>` finds components, docs, packages, and commands. Search before writing a new widget.
- `dart run nimvello_cli component <Name>` prints constructor parameters, docs, and any installed keyboard, label, and theme override guidance. Read it before using an unfamiliar API; do not guess parameters or assume guidance exists for every export.
- `dart run nimvello_cli docs <topic>` prints a guide. Read `architecture` and `boundary` before moving code between layers.
- `dart run nimvello_cli doctor` checks wiring and the SDK baseline.
- Add `--json` to `search`, `component`, `docs`, or `manifest` for a versioned envelope. Branch on the error `code`, not the message.

Rules:

- Domain models, routes, endpoints, permissions, copy, and brand stay in the app.
- `nimvello_flutter_ui` components are controlled: the caller owns values and callbacks.
- UI permission checks are not backend authorization.
- No secrets in this file or in `.ai/`.
- After a change run `dart format .`, `flutter analyze`, and the tests for what you touched.
<!-- nimvello:agents:end -->
