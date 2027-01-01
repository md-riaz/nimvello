# AGENTS.md

## Nimvello rules

- Framework changes follow the work packages and the API convention in [`docs/redesign-spec.md`](docs/redesign-spec.md).
- Follow `nimvello.md` and `nimvello.part2.md` for historical planning context.
- For **architecture**, the canonical source of truth is `docs/architecture.md` (the shipped, corrected layering) — not the `nimvello.md` / `nimvello.part2.md` planning docs, which are historical and may conflict with it. For logout safety, the source of truth is the shipped implementation in `packages/nimvello/lib/src/auth/logout_coordinator.dart` (participant-based teardown via `NimvelloLifecycleRegistry`), not either planning doc.
- **Default architecture is plain constructor dependency injection.** App controllers extend `NimvelloController` / `NimvelloFormController` / `NimvelloPaginatedController` and own their own screen-local Rx state. Per-module *business* services are plain classes (not `GetxService`), wired by constructor injection in each module's factory (`{name}_module.dart`), exactly as `nimvello new` / `make:module` generate — preferred over `Bindings` + `Get.find` service-location because the dependency graph stays explicit and compile-checked. The one place app code legitimately uses `GetxService` is genuinely app-wide *session* state (current org, current user, feature flags), the same tier as the framework's own `AuthService`/`FeatureService`. This is an opinion about DI **only** — Nimvello otherwise builds on GetX (reactivity, routing, `GetxService` for session state, and `Get.put`/`Get.find` under the hood). Default to plain classes + module factories for per-module business services and constructor injection over Bindings-based DI; see `docs/architecture.md` → *Nimvello and GetX* and *Where shared state lives* for the rationale.
- Controllers contain local UI state and screen actions only.
- Repositories/data sources handle data access only. `make:module` generates controller → repository (`ApiRepository`) → API; `--full` adds a service and a data source. Add those layers only when they have work to do; see `docs/architecture.md` → *When to add a service or a data source*.
- Keep MVP focused: no Supabase, GraphQL, payments, chat, or visual builders. But several capabilities beyond the original MVP ARE shipped and must not be treated as out of scope: offline support via the installable `packages/nimvello_offline` plugin (`nimvello install nimvello_offline`) — now an offline-first data layer (reactive local reads + optimistic writes + write outbox) over `packages/nimvello_db`; the reactive local database `nimvello_db` itself (drift; native and web WASM SQLite, with `watch*` reactive reads); push/on-device notifications via `make:notifications` / `install:push --fcm|--local` (see `docs/notifications.md`; FCM push ships as the optional `nimvello_fcm` adapter, so Firebase is out of scope only as a general backend, not for push); and installable, offline-capable web (PWA) via `nimvello make:pwa` (see `docs/pwa.md`).
- Public API should remain facade-like and simple.

## Framework / App layer boundary

Before adding or moving any code, read [`docs/framework-app-boundary.md`](docs/framework-app-boundary.md).

The short version:
- **Framework** (`packages/nimvello/`) owns horizontal infrastructure: HTTP, auth, routing, storage, theme, pagination, feature flags, permissions, notifications, generic UI primitives, controller bases. Zero domain or brand knowledge.
- **App** owns domain models, data sources, controllers, pages, brand theme, route definitions, and any capability needed by only one app (YAGNI).

**Decision shortcut** — if the code would need to be rewritten for a different-domain app, it's app-layer. If it references a domain model, route name, or brand token, it's app-layer. When unsure, consult the gray-zone verdicts table in the doc.

Key patterns enforced in the demo (`examples/claude_clone/`):
- Feature flags registered once in `main()`, not in controllers.
- All mutation methods guard local-state updates on the `Result` of the call: `if (await run(...) case Failed()) return;`.
- Optimistic updates roll back on failure.
- `loadEarlier` preserves scroll position via `maxScrollExtent` delta jump.

## Windows plugins: never unregister a channel handler in a destructor

A plugin destructor runs while the Flutter engine is being destroyed, when the desktop messenger has no engine any more. `SetMethodCallHandler(nullptr)`, the same call on an event or basic message channel, and Pigeon `SetUp(messenger, nullptr)` then crash the app at exit. Leave channel handlers registered: the registrar releases them right after the plugins.

Still clean up what does not touch the messenger (windows, timers, window proc delegates), so that no late native callback can call `InvokeMethod` on a destroyed plugin. Do not add a Windows dependency that breaks this rule. The Windows exit check in `tool/windows_startup_smoke.py` covers it.

## GetX reactive patterns — traps worth knowing

Nimvello uses GetX reactivity, and these are correctness traps, not style
preferences: each one produces **silent runtime breakage in release mode** —
no red error widget, just blank grey areas, stale values, or memory leaks.
They're spelled out with the *why* so the model is easy to reason about; learn
it once and reactive UI stays predictable.

### Mental model

`Obx(() => ...)` records every `Rx<T>.value` read that occurs **synchronously
inside the builder on its first execution** and subscribes to those observables.
If zero reads occur, GetX throws "improper use" (silently swallowed in release
mode), the `Obx` becomes an `ErrorWidget` that claims infinite height, and any
sibling `Expanded` child collapses to zero — producing a blank grey body.

---

### Anti-pattern 1 — Rx object passed to child without `.value` read *(the silent killer)*

Flagged by the `obx_missing_reactive_read` lint rule.

```dart
// WRONG: RxList object passed; no .value read → no subscription registered
Obx(() => NimvelloAttachmentStrip(attachments: controller.attachments))

// CORRECT: .isEmpty reads the reactive value; subscription is registered
Obx(() {
  if (controller.attachments.isEmpty) return const SizedBox.shrink();
  return NimvelloAttachmentStrip(attachments: controller.attachments);
})
```

**Why it's dangerous**: `RxList<T>` extends `List<T>`, so Dart's type checker
accepts it where `List<T>` is expected — the error is invisible until release.

---

### Anti-pattern 2 — `.value` read in `build()` without `Obx`

```dart
// WRONG: value read once at build time; widget never updates
Widget build(BuildContext context) {
  return Text(controller.title.value);
}

// CORRECT
Widget build(BuildContext context) {
  return Obx(() => Text(controller.title.value));
}
```

---

### Anti-pattern 3 — `ever()` / `once()` / `debounce()` registered inside `build()`

Flagged by the `ever_in_widget_build` lint rule.

```dart
// WRONG: new listener added on every rebuild → memory leak + duplicate callbacks
Widget build(BuildContext context) {
  ever(controller.items, (v) => showCount(v.length)); // BUG
  return ...;
}

// CORRECT: register in onInit, dispose happens automatically via onClose
@override
void onInit() {
  super.onInit();
  ever(items, (v) { if (v.isEmpty) Nimvello.feedback.success('All done'); });
}
```

---

### Anti-pattern 4 — `Obx` wrapping subtree with zero reactive reads

```dart
// WRONG: Obx with no observable reads → "improper use" warning in debug
Obx(() => const Text('Static text'))

// CORRECT: remove Obx entirely
const Text('Static text')
```

---

### Anti-pattern 5 — optimistic update not rolled back on error

Every mutation that does a local-state optimistic update must restore it when
`run()` returns a `Failed`:

```dart
Future<void> toggleStar() async {
  final prev = conversation.value.isStarred;
  conversation.value = conversation.value.copyWith(isStarred: !prev); // optimistic
  final result = await run(() async { /* API call */ });
  if (result case Failed()) {
    conversation.value = conversation.value.copyWith(isStarred: prev); // rollback
  }
}
```

---

### `nimvello_lints` enforcement

Anti-patterns 1 and 3 above are enforced by `packages/nimvello_lints`.
Enable the Dart analyzer plugin in apps that use Nimvello:

```yaml
# analysis_options.yaml
plugins:
  nimvello_lints:
    path: ../../packages/nimvello_lints # relative to analysis_options.yaml
```

Run `flutter analyze` — violations surface as warnings/errors at the call site.

## Documentation is part of the change

Docs must match shipped code; `tool/check_docs.sh` enforces it in CI. A PR that changes a public contract updates the matching registry and docs in the same change:

| Change | Update |
|---|---|
| New, renamed, or removed `nimvello_flutter_ui` export | `packages/nimvello_flutter_ui/components.json` and `docs/packages/ui.md` |
| New CLI command or flag | `nimvelloCommands` in `packages/nimvello_cli/lib/nimvello_cli.dart` |
| New installable package | `nimvelloPackageCatalog`, a `docs/packages/` page, the `mkdocs.yml` nav, a package `README.md` |
| New generated file or `.ai/` template | `docs/scaffolding.md` / `docs/ai-ready.md` |
| Constructor, enum, or behavior change in a documented API | the page that documents it |
| Architecture change | `docs/architecture.md` (link to it; do not restate it elsewhere) |
| Deprecation or removal | the docs above, plus `CHANGELOG.md` |

Then run `tool/check_docs.sh --write` and commit the regenerated tables. Blocks between `<!-- generated:… -->` markers are never edited by hand. Describe what ships, not what is planned; put plans in `docs/roadmap.md` under *Later*.

## Engineering standard

- Fix the cause once, at the layer that owns it. A new flag, counter or string match that works around a design problem is a signal to change the design.
- Model states and failures as types (sealed classes, results). Do not branch on error strings.
- Give each piece of state one owner and expose it read-only.
- Depend on small interfaces through constructors, so tests use fakes instead of globals.
- Keep files and classes to one job. Test behaviour, not implementation.
- One concern per PR. State the design and its trade-offs in the description, and leave nothing half-migrated.

## Quality gates for multi-agent workflows

- Every finding from a scan or review agent gets an independent verifier agent before it is reported or acted on. The verifier must confirm the finding against the actual code — unverified findings are dropped.
- Fix loops (agent retries the same failing check) stop after two rounds with no progress. If two consecutive fix attempts leave the same failure, escalate to the orchestrator instead of retrying.

## Verification

Run focused checks for touched packages when code changes. Docs-only changes do not require analyze/test commands unless specifically requested.

The workspace baseline is Flutter >=3.50.0 / Dart >=3.14.0 (see `docs/toolchain.md`); do not add compatibility code or pins for older SDKs.

```sh
tool/check_baseline.sh
tool/check_docs.sh
flutter analyze packages/nimvello
flutter analyze examples/claude_clone
dart analyze packages/nimvello_cli
```
