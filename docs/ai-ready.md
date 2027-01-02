# AI Ready

`nimvello new` writes an `.ai/` directory into the generated app. The files give an AI assistant the app's contract in a few short files:

| File | Written by | Contents |
|---|---|---|
| `.ai/project-context.md` | `nimvello new` | Entry points: `lib/main.dart`, `lib/app/routes`, `lib/app/modules`. |
| `.ai/architecture.md` | `nimvello new` | The `Page -> Controller -> Repository -> Nimvello.api` flow, what each layer may do, and when to add a service or a data source. |
| `.ai/conventions.md` | `nimvello new` | Module directory layout, file naming, and where texts live. |
| `.ai/api-contract.md` | `nimvello new` | Optional Sanctum auth and RESTful CRUD endpoint shapes. |
| `.ai/module-map.json` | `nimvello new` | Modules and their routes, including the sample `/users` route with `--with-users`. |
| `.ai/agent-rules.md` | `nimvello new` | Rules an assistant must follow when editing the app. |
| `.ai/tasks.md` | `nimvello new` | Suggested next tasks. |
| `.ai/notifications.md` | `nimvello new`, added by `make:notifications` if missing | Notification architecture around `NimvelloNotifications.notify`, and the rule that Firebase/local-notification plugins stay out of views and controllers. |

The templates are the files in `packages/nimvello_cli/templates/ai/` (see [Contributing](contributing.md)). They describe the generated app, not the framework: the architecture they summarize is the one in [Architecture](architecture.md), with plain constructor-injected services.

`nimvello new` also writes an `AGENTS.md` with a short managed section that tells an assistant to look components, docs, and commands up with the CLI instead of guessing. `nimvello make:agents` adds or refreshes that section in an existing app. See [Agent Tooling](agent-tooling.md). The managed instructions direct agents to read installed keyboard, label, and theme override guidance when available; missing guidance does not mean no accessibility work is needed.

Keep the files short, and update them when you add modules, API endpoints, permissions, or notification adapters. For framework-level context aimed at assistants, see `docs/llms.txt`.
