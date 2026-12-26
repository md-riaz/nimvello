# Docs

Guides for Nimvello. The published site navigation is defined in `mkdocs.yml`.

**Core journey**

- [First app](first-app.md) — run a users list, add an email field, and connect an API.
- [Getting Started](getting-started.md): add the dependency, boot config, building without a backend.
- [Architecture](architecture.md): the canonical layering guide — constructor injection, where shared state lives, Nimvello and GetX.
- [Auth](auth.md): bearer-token flow, custom drivers, and the logout safety contract.
- [API Client](api-client.md): `Nimvello.api`, responses, errors, and mock data sources.
- [Permissions](permissions.md): frontend helpers with backend enforcement.
- [Notifications](notifications.md): notification architecture, and adapters.
- [Localization](localization.md): `lang/` files, `.trans()`, and switching the language.
- [Scaffolding](scaffolding.md): generated app, module, auth, and notification files.

**Reference**

- [Forms](forms.md): validation rules, and server errors under their fields.
- [Commands](commands.md): CLI commands and installable packages (generated from the CLI registries).
- [Framework / App Boundary](framework-app-boundary.md): what belongs in the framework and what belongs in an app.
- [Plugins](plugins.md): the `NimvelloPlugin` contract and how packages wire in.
- [Web & PWA](pwa.md): `make:pwa`, the service worker, and offline web.
- [Toolchain baseline](toolchain.md): required Flutter/Dart versions and dependency status.
- [AI Ready](ai-ready.md): the `.ai/` context files generated apps ship with.

**Official packages**

- [nimvello_offline](packages/offline.md), [nimvello_db](packages/db.md), [nimvello_env](packages/env.md), [nimvello_fcm](packages/fcm.md), [nimvello_local_notifications](packages/local-notifications.md), [nimvello_flutter_ui](packages/ui.md).

**Project**

- [Example apps](examples.md), [Contributing](contributing.md), [Roadmap](roadmap.md), [MVP Scope](mvp.md).
- [ADR 0001 — Package graph](adr/0001-package-graph.md): proposed split of `packages/nimvello` (not yet approved).

Root `nimvello.md` and `nimvello.part2.md` are historical planning documents. They conflict with the shipped framework in places and are not a source of truth.
