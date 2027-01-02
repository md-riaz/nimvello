# 2 — Architecture

**What you'll learn:** How a Nimvello feature is actually wired together — controller, repository, and the layers you can add — why the framework's default for assembling a feature is plain constructor injection, and how that sits alongside the GetX you already know.

---

## Startup

`Nimvello.boot()` builds one `NimvelloRuntime`: the config, the services and the plugins, each service passed what it needs by constructor. `Nimvello.x` reads it and throws a `StateError` before boot. GetX gets the services only once every plugin has registered, so app code may use `Get.find` after `boot` returns. An app boots once: a second `boot()` throws until `Nimvello.reset()` (or `Nimvello.runtime.dispose()`) took the first down. A failed boot and `reset()` share that teardown, and `reset()` also clears the rest of GetX. `Get.reset()` alone does not unboot.

`Nimvello.boot()` only does what picks the first route and paints it. The auth resume, plugins' `afterFirstFrame` (notifications start there) and the app's own tasks run after the first frame. See [Startup performance](performance.md).

## API convention

Every capability has one entry point, one contract, a fake and typed failures. The rules and the work to get there are in the [redesign spec](redesign-spec.md#the-api-convention).

## Navigation

`Nimvello.nav` returns `NimvelloNav`: `to`, `off`, `offAll`, `back`, and the open page's `arguments` and `parameters`. The default works on the navigator of `Get.key` and throws a `NavigationException` when none is mounted. `to` and `off` return `null` for the route that is already open. A class you test takes `NimvelloNav` in its constructor; `Nimvello.boot(nav: ...)` replaces the default. A replacement says in `isReady` when it can open pages; a notification tap waits for that. In tests, `FakeNav` from `package:nimvello/testing.dart` records the calls and needs no widgets:

```dart
final nav = FakeNav(results: {'/pick': 'photos'});
await Nimvello.testBoot(nav: nav);
// ... run the code under test
expect(nav.calls, [const NavCall.to('/pick')]);
```

Route guards are `Nimvello.authOnly`, `guestOnly()` and `guard()`; see [Protect routes](auth.md#protect-routes).

## Theme mode

`Nimvello.theme` returns `NimvelloTheme`: `mode`, the `ThemeMode` of `material_ui`, and `setMode`. The mode is `system` until one was chosen, is read at boot from `nimvello.theme.mode` in storage, and is reactive, so put your `MaterialApp` in an `Obx` and pass `themeMode: Nimvello.theme.mode`. Nothing else applies it, and the `MaterialApp` that `nimvello new` generates doesn't pass it until you do.

`setMode` applies the mode at once. When it can't be stored it goes back to the stored mode and throws a `StorageException`, so call it through `run()` or catch it. A class you test takes `NimvelloTheme` in its constructor; `Nimvello.boot(theme: ...)` replaces the default, and `FakeTheme` from `package:nimvello/testing.dart` stands in for it in tests:

```dart
final theme = FakeTheme(mode: ThemeMode.dark);
await Nimvello.testBoot(theme: theme);
```

## UI boundary

Core is UI-agnostic. The app owns its root, theme, widgets, and FeedbackPresenter passed to Nimvello.boot. Without a presenter, messages are no-ops and confirmation throws. `package:nimvello/material.dart` has `MaterialFeedbackPresenter`, a library apart from `nimvello.dart` so that the main export stays UI-free. It shows snack bars and dialogs on the navigator of `Get.key`, or of the `navigatorKey` you pass; before that navigator is mounted it drops messages and `confirm` throws. Above the navigator it needs the `ScaffoldMessenger` and `MaterialLocalizations` of `material_ui`. A `material_ui` `MaterialApp` has both. `GetMaterialApp` builds the `MaterialApp` of `package:flutter`, so add `localizationsDelegates: [DefaultMaterialLocalizations.delegate]` and `builder: (context, child) => ScaffoldMessenger(child: child!)` from `material_ui`, or messages are dropped and `confirm` fails. In tests, `FakeFeedback` from `package:nimvello/testing.dart` records them: `Nimvello.testBoot(feedback: FakeFeedback(confirms: true))`. nimvello_flutter_ui is an optional Material theme foundation; see [nimvello_flutter_ui](packages/ui.md).

[nimvello_core](packages/core.md) owns the shared plugin and logout lifecycle
contracts, and the [failure types](packages/core.md#failures-and-results). The umbrella composes configuration and HTTP integration.

File and image picking and attachment state live in the optional [nimvello_media](packages/media.md) plugin; `nimvello` does not depend on it.
Apps add it with `nimvello install nimvello_media`, which passes
`NimvelloMediaPlugin()` to `Nimvello.boot()`.

[nimvello_http](packages/http.md) owns the HTTP client, response types, and
interceptors. The umbrella supplies its API configuration and request session
when it creates `Nimvello.api`.

[nimvello_auth](packages/auth.md) owns the auth service, settings, user/session
types, the `AuthDriver` contract for [how an app signs in](auth.md#custom-drivers), and the logout-handler contract. The umbrella still owns
`LogoutCoordinator`, which composes the auth service with routing and
participant-based lifecycle teardown.

## The stack

Every Nimvello feature follows the same vertical slice, from a user action down to the network:

```text
View
  ↓  user events, navigation
Controller (extends NimvelloController / NimvelloFormController / NimvelloPaginatedController)
  ↓  owns screen-local Rx state (loading, error, items, ...)
Repository (extends ApiRepository<T, ID>, or implements Repository<T, ID>)
  ↓  data access, injected by constructor
Nimvello.api / Nimvello.storage
```

The convention: **each layer talks to the layer directly below it.** A view goes through a controller rather than calling a repository; a controller goes through a repository rather than calling `Nimvello.api` directly. Keeping the seams in one direction is what makes a feature easy to read, test, and swap pieces of.

### When to add a service or a data source

Two more layers are available, and a feature needs neither at first. Add one when it has work to do, not to pass calls on:

- **A service** (a plain Dart class, not a `GetxService`) goes between controller and repository. Add it for a business rule that uses several repositories, or that several controllers share.
- **A data source** (implements `RemoteDataSource<T, ID>`) goes below the repository. Add it when the repository chooses between sources, such as the API and a local cache.

`make:module --full` writes both. In a small module, add the class, take it in the constructor of the class above it, and construct it in the module factory. The pages stay the same.

## Nimvello and GetX

Nimvello is built **on** GetX, not against it — if you know GetX, most of what you know carries straight over. Nimvello keeps:

- **GetX reactivity** (`.obs` / `Rx` / `Obx`, and workers like `ever` / `debounce`) as the state-binding model, everywhere.
- **`GetxService`** for genuinely app-wide *session* state — the framework's own `AuthService`, `FeatureService`, and `ConnectivityService` are `GetxService`s, and your session services (current org, current user) belong at that same tier.
- **GetX routing** (`GetPage` / `AppPages`, route middleware) wherever an app wants declarative routes — `examples/claude_clone` uses exactly that.
- **`Get.put` / `Get.find`** under the hood — the plugin system registers app-wide services this way, and the session-service facade shown later reads them back with `Get.find`.

Nimvello adds an opinion in exactly one place: **assembling a feature's dependencies**. For that one job it recommends a plain per-module factory (constructor injection) over `Bindings` + `Get.find` service-location, and it recommends keeping per-module *business* logic in plain classes rather than `GetxService`. That's a default with a rationale — explained in the next section — not a rule against GetX. Where GetX's idioms shine (reactivity, routing, app-wide singletons) they stay first-class. So when this guide says "prefer the module factory," read it as *this is the recommended default and here's why*, not *the GetX way is forbidden*.

## Wiring: plain constructor injection (the default)

To assemble a module, Nimvello's default is a hand-written factory rather than `Get.lazyPut` / `Get.find()` / a `Bindings` subclass — for the concrete reason spelled out just below. Every module `nimvello new` / `make:module` generates ships a `{name}_module.dart` factory that wires dependencies by hand:

```dart
class UsersModule {
  const UsersModule._();

  static UsersController controller() =>
      UsersController(const UsersRepository());
}
```

A page receives its controller from the module factory (`UsersModule.controller()`) as a constructor argument. In the default app scaffold, `AppRouter.page` calls that factory once per mounted route and invokes the controller's GetX lifecycle. When Flutter disposes the route, the controller's `onClose()` runs, including cleanup such as canceling subscriptions registered via `listenStream`. See [Scaffolding](scaffolding.md#scaffold-a-crud-module) for the route wiring.

Services, when a feature has them, are **plain Dart classes — not `GetxService`** — that hold business logic and delegate to a repository. A service is not an app-wide singleton by default, but it *is* where shared/business data belongs: if two screens need the same data, share a repository/data-source instance (or a plain service wrapping it) across the module factories that need it. Controllers stay screen-local — they hold their own UI state and delegate everything else, never the other way around. App **business/module** services stay plain classes; the one place app code legitimately reaches for a `GetxService` is genuinely app-wide *session* state (current org, current user, ...), the same tier the framework's own `AuthService`/`LogoutCoordinator` occupy — see [Where shared state lives](#where-shared-state-lives).

## Controllers own their own Rx state

`NimvelloController` gives every controller `loading` (`RxBool`), `failure` (the `NimvelloFailure` of the last run that failed), and a `run()` helper that wraps async work, returns a [`Result`](packages/core.md#failures-and-results) and reports success or failure through FeedbackPresenter:

```dart
class UsersController extends NimvelloFormController {
  final UsersRepository repository;
  UsersController(this.repository);

  Future<Result<List<UsersModel>>> load() => run(repository.index);
}
```

A caller switches on the result, and guards a local change with `if (await run(...) case Failed()) return;`. The text on screen is never what was thrown:

- `failure.message` is the translated text of the kind of failure. Its keys are `failure.network`, `failure.timeout`, `failure.unauthorized`, `failure.forbidden`, `failure.validation`, `failure.not_found`, `failure.server`, `failure.storage` and `failure.unexpected`. `NimvelloConfig.errorFormatter` replaces it, and returns `null` for the failures it leaves alone. `failure.cause` is for logs.
- `controller.errorMessage` is that text for `controller.failure`, or the `errorMessage` given to the run. Both are reactive, and `clearFailure()` removes them.
- `loading` lasts until the last of the overlapping runs ends. Starting a run clears `failure`; one that succeeds does not, so a run never hides the failure of another that overlaps it.

For list screens, `NimvelloPaginatedController<T>` (page-number pagination) and `NimvelloCursorController<T, C>` (cursor pagination) add `items`, `hasMore`, `reload()` (which replaces a load that still runs), and `loadMore()` (one page at a time) on top of the same `loading`/`failure`/`run()` base — **the controller itself owns that screen's Rx list**, not a separate service. For forms, `NimvelloFormController` adds a form key, validation rules, and the server's `errors` by field name (see [Forms](forms.md)). This screen-local Rx state (`loading`/`failure`/`items`/`errors`) is the only state a controller should own directly; shared or cross-screen data belongs elsewhere — a reactive query, a plain feature service, or a session service depending on its scope — never duplicated across controllers. [Where shared state lives](#where-shared-state-lives) covers which is which.

For binding a reactive source — e.g. a `nimvello_db`/`nimvello_offline` `watch*` stream — into that Rx state, `NimvelloController.listenStream(stream, onData)` subscribes and automatically cancels the subscription when the controller is disposed, so a controller never has to hand-manage a `StreamSubscription` field or an `onClose` cancel call itself.

## Where shared state lives

"Shared state" is not one thing, and it does **not** automatically mean "make a `GetxService`." Pick a home by the state's **scope and lifetime**, not by whether more than one widget reads it:

| State | Home | Example |
|---|---|---|
| One screen's UI state | The **controller** (`NimvelloController` Rx fields) | `loading`, `failure`, the current list/page, form `errors` |
| Shared **records**, **in memory** (no persistence needed) | An **app- or feature-scoped service** holding reactive collections (`RxList`/`RxMap`), fed by your source (websocket/poll/fetch) — the single source of truth | Live chat threads, or a cart, shared by a list screen and a detail screen |
| Shared records that must **persist / work offline / survive restart** | The **reactive data layer** (`nimvello_db` / `nimvello_offline`) | Message history, a cached catalog |
| **Session / app-wide** value tied to login↔logout | A **session service** (a `GetxService`, or a plain class held app-wide) | Current org/tenant, current user, feature flags, locale |
| **Derived** cross-page aggregates | A **reactive query/stream/getter over whichever owner above holds the truth** — never a hand-incremented counter duplicated per page | Unread count, cart total, an app-bar badge |

> **In practice, most shared state lives in memory — start there.** The common home for shared data is an in-memory service holding reactive state: an app-wide **session service** (current user, org, settings — the kind of state nearly every app has and every screen reads; see [current-org](#example-current-org-session-state--a-session-service) below) for truly global state, or a plain feature-scoped store for a few related screens. **`nimvello_db` is the exception, not the default** — reach for it *only* when that state must **persist**, work **offline**, or survive a **restart**. It's a durability add-on layered under the same reactive reads, not the default home for shared data. Don't reach for a database just to share data between two screens.

Two rules cut through most confusion:

- **Reactivity does not require `GetxService`.** `.obs` / `Rx` / `Rxn` — or even a plain `ValueNotifier` — work in any plain class (the generated notifications module holds its `unreadCount` as a `ValueNotifier<int>`). `GetxService` buys you three specific things: an app-wide lifetime managed outside the widget tree, lifecycle hooks (`onInit`/`onClose` and **logout teardown** via `LogoutAware`), and global access without threading the instance through factories. Reach for it only when you need those.
- **The "no app-level `GetxService`" rule is about per-module *business* services** (the `UsersService` kind — those stay plain classes). It is **not** a ban on genuinely app-wide *session* state, which is the same tier as the framework's own `AuthService` / `FeatureService` / `ConnectivityService`.

### Example: current-org (session state → a session service)

A "current organization" that every page can read without re-fetching is session state: one instance, app-wide lifetime, set at login/switch, cleared at logout. Reach for a `GetxService` when you want framework-managed lifetime, global access, or a logout-teardown hook — a plain class held app-wide works too when you don't. Here it's a `GetxService` so the logout hook comes for free:

```dart
class CurrentOrgService extends GetxService with LogoutAwareDefaults {
  final _current = Rxn<Org>();

  Org? get current => _current.value;    // one-shot read, no re-fetch
  Rxn<Org> get rx => _current;           // for Obx(() => ...rx.value)

  void set(Org org) => _current.value = org;   // on login / org switch
  void clear() => _current.value = null;

  @override
  String get id => 'current_org';

  @override
  Future<void> onLogoutDispose() async => clear();  // cleared at logout
}
```

Register it in a tiny `NimvelloPlugin` (so it joins boot + logout teardown) and expose a facade for ergonomic access, mirroring `Nimvello.auth` / `NimvelloOffline.connectivity`:

```dart
class CurrentOrgPlugin extends NimvelloPlugin {
  @override
  Future<void> register(NimvelloContext context) async {
    final service = CurrentOrgService();
    context.put<CurrentOrgService>(service);
    context.onLogout(service);   // its onLogoutDispose() clears it at logout
  }
}

abstract final class Session {
  static CurrentOrgService get org => Get.find<CurrentOrgService>();
}
```

Now any page reads `Session.org.current`, binds `Obx(() => Text(Session.org.rx.value?.name ?? '—'))`, and an API interceptor can scope every request by `Session.org.current?.id` — all from one in-memory value that's fetched once and cleared on sign-out.

### Example: unread counts & badges (derived state → a reactive query)

When the underlying records already live in the reactive data layer, cross-page aggregates are **derived views**, not a second copy of the state. An unread-message count on a dashboard and the same figure as an app-bar badge are both just another `watch*` query over the same `nimvello_db` tables the conversation screens read:

```dart
class DashboardController extends NimvelloController {
  final DbTable<Message, String> _messages;
  DashboardController(this._messages);

  final unreadCount = 0.obs;

  @override
  void onInit() {
    super.onInit();
    listenStream(
      _messages.watchQuery(_messages.query().where('read', false)),
      (rows) => unreadCount.value = rows.length,
    );
  }
}
```

Because the count is derived from the single source of truth, it can never drift out of sync with the threads — every screen watching a matching query updates the instant a message is written or marked read. Prefer this over a hand-maintained counter that each page increments: that keeps a second copy of the same state, and second copies drift.

For a badge whose source isn't a table — e.g. the notification bell — bind the app bar to a shared service's reactive field instead: a session service exposing an `RxInt` read inside `Obx`, or a plain injected service exposing a `ValueNotifier<int>` read inside `ValueListenableBuilder` (the shape the generated notifications module uses). Either way the badge is a reactive *view* over one owner, not a counter the app bar maintains.

### Example: an in-memory shared store (no database)

When two screens share live data but you **don't** need persistence, offline, or restart-survival, skip `nimvello_db` — hold the state in memory in one shared service and let both screens read the same reactive collections. A cart is feature data, so this is a **plain class** — not a `GetxService` (that tier is for genuinely app-wide *session* state like current-org above). Reactivity comes from `.obs`, which needs no `GetxService`:

```dart
class CartStore {
  final items = <CartItem>[].obs;                 // every screen reads this list

  void add(CartItem item) => items.add(item);
  void remove(String id) => items.removeWhere((i) => i.id == id);
  void clear() => items.clear();

  // Derived — a getter over the same list, so it can never drift.
  double get total => items.fold(0, (sum, i) => sum + i.price * i.qty);
  int get count => items.fold(0, (sum, i) => sum + i.qty);
}
```

Both screens must read the **same** `CartStore` instance — so create it **once** at a feature-level composition root and inject that instance into each controller. Don't construct the store inside a per-route `{name}Module.controller()` factory: those are static and run again on every navigation, so each screen would get its own empty cart. Use a retained feature object that holds the store and builds both controllers from it:

```dart
class CartFeature {
  final CartStore _store = CartStore();                    // one instance for the whole feature

  ProductListController productList() => ProductListController(_store);
  CartController cart() => CartController(_store);
}
```

Construct `CartFeature` once and keep it for the feature's lifetime (hold it wherever the feature is composed — e.g. a parent module retained across those routes); both routes then pull their controller from that same instance, so they share one cart. The cart badge is `Obx(() => Badge(cart.count))`; the totals line is `Obx(() => Text('\$${cart.total}'))`. Nothing is fetched twice, and no page keeps its own copy. A live chat store is identical — swap `items` for `RxList<Message>` threads fed by your websocket.

Two scope calls to make explicitly: reach for `nimvello_db` only when this in-memory state also needs to persist or work offline; and promote the store to a **session service** (the `GetxService` + facade approach from the current-org example) only if it's genuinely app-wide — read from a global app bar on every screen and cleared on logout — rather than shared by a handful of related screens.

## Reacting to state changes (triggers & effects)

Sometimes changing one store should **automatically** trigger logic elsewhere — add an item to the cart and recompute shipping, sync the cart to the server, fire analytics, or re-check a "free shipping" promo. Nimvello offers a spectrum from explicit to fully decoupled; pick by how many reactors there are and how coupled they should be.

1. **Explicit call — the default.** If the follow-up is a direct, always-happens consequence, just call it from the method that mutates the state. It's the most traceable and matches the framework's "explicit wiring, no hidden magic" bias:

   ```dart
   class CartService {
     final CartStore store;
     final PricingService pricing;
     final AnalyticsService analytics;
     CartService(this.store, this.pricing, this.analytics);

     void add(CartItem item) {
       store.add(item);
       pricing.recompute(store.items);   // follow-up effects, right here
       analytics.track('cart_add', item);
     }
   }
   ```
   Downside: the call site must know every reactor, so it couples them.

2. **A GetX worker (`ever` / `everAll` / `debounce` / `interval` / `once`).** Register a reaction on an `Rx` inside a plain, long-lived service so it fires no matter *who* mutated the state — and the mutator doesn't know the reactor exists. Ideal for cross-cutting effects and for debounced/throttled work (autosave, sync). Keep it a **plain injected service with an explicit `start()`/`dispose()`** — a worker registered in `GetxService.onInit()` only runs when the service is put into GetX's locator, which the module-factory wiring deliberately doesn't do, so `onInit` would never fire and the worker would never register:

   ```dart
   class CartSyncService {
     final CartStore store;
     final CartApi api;
     CartSyncService(this.store, this.api);

     Worker? _worker;

     void start() {
       // Debounce so a burst of edits produces one sync, not ten.
       _worker = debounce(store.items, api.sync, time: const Duration(seconds: 1));
     }

     void dispose() => _worker?.dispose();   // always dispose workers
   }
   ```

   The feature composition root (the same retained object that holds the shared `CartStore`) constructs `CartSyncService`, calls `start()` once after wiring, and `dispose()` when the feature is torn down.

3. **A named `onX(callback)` hook — the framework's own idiom.** When you want an intentional extension point multiple modules can opt into, expose a registration method on the store, exactly like `ConnectivityService.onOnline(...)` (`nimvello_offline`) or `context.onLogout(...)`. The store keeps a listener list and notifies them; reactors hook in without the store knowing who they are.

4. **A typed domain-event stream.** For decoupled cross-module fan-out, have the store emit typed events on a broadcast `Stream` (`ItemAdded`, `CartCleared`, ...); a long-lived **service** subscribes and calls the relevant business service. The store emits; it never knows who reacts:

   ```dart
   // In CartStore:  final _events = StreamController<CartEvent>.broadcast();
   //                Stream<CartEvent> get events => _events.stream;

   class CheckoutEffects {                    // a plain, long-lived service
     final PromoService promo;
     StreamSubscription<CartEvent>? _sub;
     CheckoutEffects(CartStore cart, this.promo) {
       _sub = cart.events.listen((e) {
         if (e is ItemAdded) promo.reevaluateFreeShipping();   // a business service, not a controller
       });
     }
     void dispose() => _sub?.cancel();
   }
   ```
   A *controller* may also subscribe (via `NimvelloController.listenStream`, auto-cancelled on dispose) — but only to update **its own** screen's UI, never to drive another module's controller.

**Choosing:** a single, direct consequence → **call it explicitly** (1). A cross-cutting effect that should fire regardless of the mutation site, or needs debounce/throttle → a **worker** (2). A named extension point several modules opt into → an **`onX` hook** (3). Decoupled cross-module fan-out with typed events → an **event stream** (4).

Two rules keep reactions safe:

- **Reactions live in services, not widgets or cross-module controllers.** Cross-module automatic actions belong in a long-lived service (a plain feature service, or a session service if it's app-wide) that owns the worker/subscription *and its disposal* — never in a `build()` method, and never in a controller reaching into another module's controller. A controller may react for its own screen's UI, but not to drive other modules.
- **Always dispose, and avoid cycles.** Dispose `Worker`s in `onClose`; let `listenStream` cancel subscriptions for you. Guard against reaction loops (A updates B updates A) — prefer a one-way event flow over two stores mutating each other.

## A concrete example: the generated `users` module

This is what `nimvello make:module users --crud` actually produces (see [Scaffolding](scaffolding.md) for the full file tree):

```dart
// 1. Repository — the only layer that calls Nimvello.api.
// ApiRepository has index / show / store / update / destroy.
class UsersRepository extends ApiRepository<UsersModel, int> {
  const UsersRepository() : super('/users', UsersModel.fromJson);
}

// 2. Controller — owns loading and failure, delegates to the repository
class UsersController extends NimvelloFormController {
  final UsersRepository repository;
  UsersController(this.repository);

  Future<Result<List<UsersModel>>> load() => run(repository.index);
  // show / create / updateRecord / destroy call the repository the same way.
}

// 3. Module factory — the only place that wires the layers together
class UsersModule {
  const UsersModule._();

  static UsersController controller() =>
      UsersController(const UsersRepository());
}
```

With `--full`, the factory wires the data source → repository → service → controller chain in the same way.

## Swapping data sources

Because each class gets the one below it through its constructor — not from a locator — you swap implementations by changing what `${ClassName}Module.controller()` constructs. A test can pass a subclass of the repository that returns fixed records. `examples/claude_clone`'s `HomeController` uses exactly this: it accepts an optional data source in its constructor,

```dart
class HomeController extends NimvelloPaginatedController<ConversationModel> {
  final ConversationsDataSource _dataSource;

  HomeController({ConversationsDataSource? dataSource})
      : _dataSource = dataSource ?? MockConversationsDataSource();

  @override
  Future<PaginatedData<ConversationModel>> fetchPage(int page) =>
      _dataSource.getPage(page);
}
```

so a test, or a different environment, can pass a `RemoteConversationsDataSource` instead — with no repository in between at all for that screen.

## A richer hand-built example: `examples/claude_clone`

The generated scaffold above is the minimal shape `make:module` produces. `examples/claude_clone` is a larger, hand-built app that follows the same DI philosophy but adapts it per screen — it's a richer reference, not the CLI's baseline:

- `HomeController extends NimvelloPaginatedController<ConversationModel>` talks directly to a `ConversationsDataSource`, skipping a dedicated repository for that screen, and overrides `fetchPage` to get pagination for free.
- Routing uses GetX's declarative `GetPage`/`AppPages` list. Each route's `binding: BindingsBuilder(...)` is *only* how that route constructs its page's controller — a routing convenience, not a dependency-injection strategy:

  ```dart
  GetPage(
    name: AppRoutes.home,
    page: () => const HomePage(),
    binding: BindingsBuilder(() => Get.lazyPut(() => HomeController(), fenix: true)),
    middlewares: Nimvello.authOnly,
  ),
  ```

  This is different from the minimal `nimvello new` scaffold, which wires a `MaterialApp` to a hand-written `switch` in `AppRouter.onGenerateRoute` and constructs controllers straight from a `{name}_module.dart` factory (see [Scaffolding](scaffolding.md)). Here `BindingsBuilder`/`Get.lazyPut` does one narrow job — construct *this route's* controller as part of GetX's declarative routing — and that's a perfectly good use of GetX. The recommendation is simply not to *generalize* it into your app's dependency-injection strategy: keep dependency assembly in the module factory (below), where the graph is explicit and compile-checked, and let `BindingsBuilder` stay a routing detail.

The recommended pattern, everywhere, is the module factory: `{ClassName}Module.controller()` constructs the full dependency chain by hand and hands the caller a ready controller, exactly as shown in the generated `users` module example above. Notice that even inside `claude_clone`'s `BindingsBuilder`, the thing actually being constructed is still `HomeController()` — a plain constructor call, not a service-locator lookup of something pre-registered elsewhere. The trade-off the default is optimizing for: reaching for `Get.lazyPut`/`Get.find()` as a general-purpose locator, or an app-level `Bindings` subclass that resolves dependencies implicitly across the app, costs you that explicit, compile-checked graph — which is why the module factory stays the recommendation whichever routing style you pick.

## Key rules

- **Controllers** must not call `Nimvello.api` directly — go through a repository, or (like `claude_clone`'s `HomeController`) through a data source.
- **Services**, when used, must not call `Get.back()`, push routes, or show dialogs — those are controller/navigation concerns.
- **Repositories** are the only layer that knows where data comes from. When a feature has data sources, that knowledge moves down to them.
- **`NimvelloController.run()`** (and the `reload()`/`loadMore()` it powers on `NimvelloPaginatedController`/`NimvelloCursorController`) is the standard wrapper for async work — use it everywhere loading or failure state is needed.
- **Wiring is explicit and constructor-based**: a per-module factory (`{name}_module.dart`) constructs and injects dependencies by hand. This is the recommended DI pattern for app **modules** — preferred over a service locator or a `Bindings` subclass because the dependency graph stays explicit and compile-checked. (Genuinely app-wide *session* state is the one case registered as a singleton rather than constructor-wired — see [Where shared state lives](#where-shared-state-lives). And `claude_clone`'s per-route `BindingsBuilder` is a GetX routing convenience for constructing that route's controller — fine as routing, just keep it out of your app-wide dependency wiring.)

---

**Next:** [3 — Auth →](auth.md)
