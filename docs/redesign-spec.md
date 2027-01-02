# Nimvello redesign spec

The work plan for agents and people changing the framework. `AGENTS.md` still applies; where this spec and shipped docs disagree about current behaviour, the code wins and the doc gets fixed in the same PR.

## Definition

A framework is **opinionated conventions and consistent APIs**. Every change must either set a convention or make an API follow it.

Nimvello is a template for building apps by convention, with a few plugins, and one consistent API for everyday app work. Before adding something, ask whether most apps use it every day or it holds the convention together. If neither, it is a plugin or app code.

## Decisions already made

Do not reopen these without the owner.

1. Keep wrappers and make them consistent. Remove only a second way of doing the same thing.
2. Only repository or outbox writes are queued offline. A plain `api.post` never is.
3. No sign-in over a live session. Switching accounts ends the old session first.
4. No new features in `nimvello_realtime`, `nimvello_app_updates` or desktop input automation.
5. Baseline: Flutter 3.50.0, Dart 3.14.0.
6. Nothing is published, so breaking changes are allowed. Each one gets a CHANGELOG entry with migration.
7. Keep constructor injection, the plugin contract, logout ordering, fail-closed route guards and the repository base classes.

## The API convention

Every capability follows all six.

| Rule | Requirement |
|---|---|
| Entry | One public entry point: `Nimvello.x` for core, `NimvelloX` for packages |
| Contract | One `abstract interface class`; the entry point returns that type |
| Injection | Testable classes take the contract in their constructor. Facades are for UI, controllers and module factories. App code never calls `Get.find` for a framework capability |
| Fake | `FakeX` exported from `package:<pkg>/testing.dart`, installable through `testBoot`. No fakes in the main export. Production code imports no testing library, except `nimvello`'s facade for the default `FakeStorage` of `testBoot`, which it does not export |
| Registration | Core is registered by `boot`; packages through `plugins:` |
| Failures | A failed operation throws a typed exception. Expected outcomes are sealed results. `null` means only "nothing" or "cancelled". No empty list standing in for an error, no `debugPrint` as the only report |

`Driver` and `Adapter` name replaceable platform or vendor implementations. `Nimvello.login`, `logout` and `user` stay as documented shorthand for `Nimvello.auth`.

Generators and examples must use only these entry points.

## How agents work

- One work package (WP) per agent, in its own worktree. One concern per PR.
- Start from the listed base branch. Commit; do not push. The orchestrator merges, tests, pushes and opens the PR.
- Write the design first (contract, states, failures, migration) and put it in the report as the PR description.
- Verify the current code before changing it. Line numbers go stale.
- Behaviour tests with fakes. A bug fix needs a test that fails without it.
- A different agent reviews every PR; findings are verified before anyone acts on them.
- Stop after two attempts that leave the same failure, and report it.
- If two review rounds keep finding new defects in the same code, stop patching: cut the change back and put the rest in a design.
- Do not merge without the owner's instruction.

### Checks for every PR

```sh
tool/pub_get_all.sh
tool/check_baseline.sh
tool/check_docs.sh
dart format --output=none --set-exit-if-changed packages examples
flutter analyze            # each touched package and every example
flutter test               # each touched package and every example
dart test                  # packages/nimvello_cli
tool/generated_app_smoke.sh   # when generators or runtime packages change
```

- Regenerate CLI goldens with `UPDATE_GOLDENS=1 dart test test/golden_test.dart` and read the whole diff.
- Keep CRLF. Do not commit `.dart_tool/`, `build/` or tool-rewritten `analysis_options.yaml`.
- Update the registries and docs listed in `AGENTS.md`, plus CHANGELOG.

### Report format

Design; what changed; what was kept and why; migration; checks run with results; what is unproven.

## Work packages

Run in order. WPs marked ∥ in the same phase may run in parallel.

### Phase 1: convention in daily use

| WP | Goal | Done when |
|---|---|---|
| 1.1 (done) | Put this spec and the convention in `docs/`, link it from `AGENTS.md` and `docs/architecture.md` | `tool/check_docs.sh` passes |
| 1.2 (done) | Ship `MaterialFeedbackPresenter` and `FakeFeedback` | The generator and all examples drop their own presenters |
| 1.3 (done) | Fix generated routing: `Get.currentRoute` and `Get.arguments` stay empty, and `authOnly`/`guestOnly` cannot run under the generated `MaterialApp` | A widget test on a generated app covers route, arguments, duplicate push and a guard. The CLI prints no advice that cannot work |
| 1.4 (done) | Generators and examples use `Nimvello.nav` and `Nimvello.feedback` | No `Navigator`, `showDialog` or `Get.to` in generated output (`lib/src/generators/` of `nimvello_cli`) |
| 1.5 (done) | CLI tells the truth | `make:module` refuses outside an app; `install` reports wiring only when it wired; `make:module --crud` leaves language files alone when it keeps a module; a malformed language file changes nothing; `make:agents --dry-run` writes nothing |
| 1.6 (done) | First-run guidance | Generated README covers run, `API_BASE_URL`, commands and platform needs; `--offline` prints the server contract (client IDs, `Idempotency-Key`, CORS, full-list `pull`); `doctor` checks Linux build tools; docs say `nimvello`, not `nimvello_cli`, and promise no mock mode |

### Phase 2: contracts, duplicates, packages

| WP | Goal | Done when |
|---|---|---|
| 2.1 (done) ∥ | Contract and fake for navigation | Convention rules 1 to 5 hold |
| 2.2 (done) ∥ | Same for HTTP | Includes a typed upload result instead of a raw map |
| 2.3 (done) ∥ | Same for storage, keeping `TokenStore` and `SecureStorageException` | As above |
| 2.4 (done) ∥ | Same for media, with a picker fake; `boot` accepts a replacement | As above |
| 2.5 (done) ∥ | Same for permissions; rename the desktop OS-permission API so the two are not confused | As above |
| 2.6 (done) | Remove duplicate routes, one PR each | One local-notification API, one FCM adapter, one env entry (`NimvelloEnv`), `NimvelloNotify` registered once as the notification entry |
| 2.7 (done) | Move fakes to `testing.dart` in every package | No fake in a main export |
| 2.8 (done) | Make `media` an optional plugin: `nimvello` no longer depends on `nimvello_media`. No packages are merged (owner decision) | `nimvello install nimvello_media` adds it. Install catalog, generators, docs and lockfiles updated; smoke script passes |

### Phase 3: typed failures

| WP | Goal | Done when |
|---|---|---|
| 3.1 (done) | `sealed class NimvelloFailure` (network, timeout, unauthorized, validation, server, storage unavailable, unexpected) and `Result<T>` | Every exception maps to one failure; `cause` is kept for logs |
| 3.2 (done) | `NimvelloController.run` returns `Result<T>`; UI text is derived from the failure and translated | No raw Dio text on screen; the `error.value.isNotEmpty` pattern is gone from code, generators and `AGENTS.md`; concurrent runs do not clear each other |
| 3.3 (done) ∥ | Media throws typed failures; cancel stays `null`. Denied permission gets its own case | No swallowed error. A screen can tell a denied permission from another failed pick |
| 3.4 (done) ∥ | Notifications expose failures to the app | No `debugPrint`-only path |

### Phase 4: core redesign

Each needs its design approved by the owner before code.

| WP | Design | Invariants |
|---|---|---|
| 4.1 Auth session (done) | [Design](design/auth-session.md) (implemented). One machine: `SignedOut`, `SignedIn(session)`, `Ending(session)`; sign-in attempt tracked separately. It alone writes state and credentials; apps read | A closed session cannot write (`session.commit`). Every request carries its own session's credential. Sign-in over a live session is refused. No path leaves one user's data with another's session, including a failed logout hook, a stored user that fails to restore, and process death mid-switch. Token writes are serialized and owned by the session, so a slow or failed write cannot lose or bring back a token (Darwin deletes before it re-adds). Cleanup reports success or failure as a type, and a timed-out cleanup is still pending. See the [known gaps in PR #192](https://github.com/md-riaz/nimvello/pull/192) |
| 4.2 Outbox (done) | [Design](design/outbox.md) (implemented). One database table owns queued writes and retries. `outbox.commit(local:, op:)`; HTTP retries safe reads only | Local change and queued operation share a transaction. One immutable ID per operation. FIFO per record. A rejected write stays visible as `failed`. No flags passed between packages in `options.extra` |
| 4.3 (done) Runtime | [Design](design/runtime.md) (approved). One typed object behind the facade (done); notifications is a plugin (done; media is one since 2.8) | No `late` statics or manual undo list; `boot` failure leaves nothing registered |

Keep from today: `AuthDriver`, `AuthSink`, link health, offline restore, time-limited logout hooks, and the behaviour in `docs/auth.md` for unavailable secure storage.

### Phase 5: maintainability

| WP | Goal | Done when |
|---|---|---|
| 5.1 (done) | Split `bin/nimvello_cli.dart`: one file per command, pure generators, one writer that validates before changing anything | Goldens unchanged in pure moves |
| 5.2 (done) | Templates as files, embedded at build time | CI checks the generated file is current |
| 5.3 (done) | Split `DesktopCoordinator` into window, tray and session controllers | Existing desktop tests and the Windows exit check pass |
| 5.4 (done) | Facades for realtime, updates and theme mode | Convention holds; no new features |

## Release gates

- One real app in daily use on the framework.
- Android, iOS and web integration tests: login, secure storage, offline sync, database upgrade.
- CI on the minimum and the latest stable Flutter.
- Versioning and deprecation policy, real changelogs, tagged releases.
- Each package has its own version and changelog and can be published alone, so a plugin update needs no core release.

## Not planned

Replacing GetX; new backends; new UI components beyond what a WP needs.
