# Changelog

## Unreleased

### Fixed

- A CLI command that refuses, or that cannot write one of its files, no longer leaves the project half changed. It checks every target before it writes the first, so for example `nimvello install nimvello_fcm` in an app with hosted packages no longer adds `nimvello_notifications` before it refuses. External commands such as `flutter pub get` and `flutter create` are not rolled back. A target that a link leads outside the project is refused. The two database files for the web are the exception: when `web/` cannot take them, the command says which file to copy and goes on.
- A session that another instance over the same stores replaced is left when it ends: the app opens the logout route, cancels the user's requests and resets feature flags and notification state, without running logout hooks or deleting stored data.
- A logout and a sign-in no longer throw `StorageException` when another instance rewrites the session record during a logout hook, and don't record over a session stored meanwhile.
- Reading the session record no longer reloads the preference cache, which could revert another preference that was being written.
- Writes of the Linux and Windows record file at the same moment, also by isolates of one process, no longer share a temporary file.
- A logout hook that awaits `logout()` no longer waits on its own run until the hook times out.

### Known limitations

These need two instances over one store, such as two web tabs or an app and a background isolate.

- A replaced session is noticed only when this instance ends its session: by `logout()`, by the sign-in driver, or by a 401.
- `logout()` on an instance that is already signed out ends the session that another instance stored.
- Writes to the session record check and then write, without a lock across processes.

### Changed

- Breaking: `nimvello_realtime` has a plugin. Pass `NimvelloRealtimePlugin()` to `Nimvello.boot()` and open connections with `NimvelloRealtime.realtime.connection(...)`, which replaces the `RealtimeConnection(...)` constructor; `FakeRealtime` is in `testing.dart`. `send` throws `RealtimeException`. The package now depends on `nimvello_core`. See [migration](docs/migration/v-next.md#realtime).
- Breaking: `nimvello_app_updates` is a plugin. Pass `NimvelloAppUpdatesPlugin()` to `Nimvello.boot()` and read `NimvelloAppUpdates.updates`, an `AppUpdates`; the implementation is `StoreAppUpdates`, and `FakeAppUpdates` is in `testing.dart`. A failed operation throws `AppUpdateException`: `UpdateStatus.failed`, `UpdateAction.failed` and `UpdateCheck.error` are removed. See [migration](docs/migration/v-next.md#app-updates).
- `Nimvello.theme` is the stored theme mode: `NimvelloTheme`, with `mode` and `setMode`, a `theme:` argument of `boot` and `testBoot`, and `FakeTheme`. It keeps the mode in `nimvello.theme.mode`, so an app that used the earlier recipe moves its key. `nimvello_lints` counts `Nimvello.theme.mode` as a read in an `Obx`. See [migration](docs/migration/v-next.md#theme-mode).
- Breaking: notifications are a plugin in `nimvello_notifications`, which the umbrella no longer depends on. `Nimvello.notify`, the `boot` parameters `notify`, `pushAdapter`, `localAdapter` and `onNotificationTap`, `NimvelloConfig.notifications` and `BootPhase.notifications` are removed; pass `NimvelloNotificationsPlugin()` and read `NimvelloNotifications.notify`. `nimvello new` apps no longer carry notification code, and `make:notifications`, `install:push` and installing an adapter install the package first. `PermissionService`, `FeatureCheck` and `NimvelloNav` are in `nimvello_core`, and plugins get `context.plugins` and `context.onSession`. See the [migration guide](docs/migration/v-next.md#notifications-plugin).
- Breaking: `boot()` builds one `NimvelloRuntime` that `Nimvello` reads. A second `boot()` without `reset()` throws, every service of `Nimvello` throws before boot, `Nimvello.config` is read-only, and GetX holds the services only after every plugin registered, so a plugin's `register` uses `context.find`. See [migration](docs/migration/v-next.md#runtime).
- A failed boot and `reset()` run the same disposal, in the reverse order of creation. Plugins add to it with `context.onDispose`; `NimvelloDbPlugin` closes the database it opened and `NimvelloDesktopPlugin` its service. Functions of `context.onStop` run first: `reset()` ends sign-ins at once, and `nimvello_offline` stores the answer of the write it is sending before the database closes.
- Breaking: `RetryInterceptor` retries only `GET`, `HEAD` and `OPTIONS`. `retryKey`, `autoKeyExtra` and `retryNonIdempotent` are removed, an `Idempotency-Key` header no longer makes a write repeat, and `TRACE` or a request with a multipart body is not retried. See [migration](docs/migration/v-next.md#retries).
- Breaking: `nimvello_offline` keeps offline writes in an outbox table of `nimvello_db`, which it now requires, on the web too. A write is stored in one transaction with its local change (`outbox.commit`, `OfflineFirstRepository`), and a refused one is kept as failed instead of dropped. A plain `api.post` made offline is no longer queued. `OfflineRequestQueue`, `OfflineRequest`, `OfflineQueueInterceptor`, `onRejected`, `excludedPaths`, `shouldQueue` and `unscopedPathsToQueue` are removed, and `NimvelloOffline.queue` is `NimvelloOffline.outbox`. `nimvello install nimvello_offline` installs `nimvello_db` too. A `make:module --offline` module marks a record with a refused change as not saved and offers Retry and Discard; a module made earlier needs its own listener. `Outbox.discardWhere`, `Outbox.markReported`, `OfflineFirstRepository.watchRefused`, `discard` and `ApiHttpClient.sendIfExtra` are new. A driver update that changes the user of a session is applied once their secret is stored, so that a token never goes with another user. Writes of the earlier queue move into the outbox at the first start. See [migration](docs/migration/v-next.md#offline-outbox).
- Breaking: a `logout()` made by a logout hook is answered at once with `Pending` instead of getting the running future. `LogoutHandler` implements `leave`, `NimvelloStorage` implements `fetchString`, `NotificationService` implements `forgetUser`, and `SessionRecordStore.read` answers what is stored now. `StorageService` takes `preferencesPrefix` for apps that call `SharedPreferences.setPrefix`. See [migration](docs/migration/v-next.md#replaced-sessions-and-shared-stores).

- Breaking: a request belongs to the session that is open when it is made. `ApiHttpClient(readToken:)` is replaced by `session:`, a `RequestSession? Function()`, and `ApiClient.onUnauthorized` is removed: a 401 goes to the request's `RequestSession.reject`. `NimvelloApiService` takes `session:` instead of `storage:`, `sendToken:` and `readToken:`, and without it sends no token. A request whose session has ended is not sent. The token is kept in memory, so the storage is not read for each request; a newer one that another isolate stored is taken over after one failed request. `RequestSession` is a new export. See [migration](docs/migration/v-next.md#request-sessions).
- Breaking: a logout cleanup has a result. `logout()` returns `Future<CleanupResult>` (`Clean` or `Pending`), hooks that throw or time out are recorded and retried, and somebody else's sign-in throws `CleanupPendingException` while one stays pending. `LogoutAware` needs a stable `id`, `LogoutHook` takes `id:`, `NimvelloContext.onBeforeLogout` takes an id first, and a second participant with a taken id throws. `LifecycleRegistry.beforeLogout`, `afterLogoutNavigation` and `onLogoutDispose` are replaced by `cleanup()`, `AuthService(onUserReplaced:)` is removed, and a `LogoutHandler` returns the result and implements `clean`. `CleanupResult`, `Clean`, `Pending` and `LogoutCleanup` are new exports. See [migration](docs/migration/v-next.md#logout-cleanup-results).
- Breaking: the session is stored as one record and a secret per session revision, never overwritten; on Linux and Windows the record is a file replaced atomically. A session of an earlier version is moved at the first start, and rolling an app back signs the user out. `AuthService.hasStoredUser` and `storedUserId` are replaced by `storedData`. `AuthService(tokenStore:)` and `AuthService.tokenStore` are removed: pass a `secretStore` that implements the new `SessionSecretStore`. The token is no longer in `storage.getToken()`: use `Nimvello.auth.token()`, or `AuthService.storedSecret(storage)` in a background isolate. An interrupted logout finishes at the next start, and a session that can't be restored keeps its owner, so that somebody else's sign-in runs the logout hooks first. `nimvello_auth` depends on `path_provider`. See [migration](docs/migration/v-next.md#auth-session-storage).
- Breaking: signing in over a live session throws `AlreadySignedInException`; call `logout()` first. Changes to the session run one after another, so `logout()` waits for a write of the session that is under way, and `me()` returns `null` for a guest. `LogoutCoordinator` no longer sets `AuthService.state`. `nimvello` and `nimvello_auth` now export `Session`, `SignedOut`, `SignedIn`, `Ending`, `SignInAttempt`, `NoAttempt`, `Attempting`, `Challenged` and `SessionHandle`, names that can clash with your own. See [migration](docs/migration/v-next.md#auth-sessions).
- Breaking: notification failures reach the app. `Nimvello.notify.fetch`, `markAsRead`, `markAllAsRead`, `registerDeviceToken`, `requestPermission` and the local notification actions throw a `NimvelloFailure`; `initForUser`, `initLocal` and `disposeForUser` complete and put what failed into the new `NotificationService.lastFailure`. A notification list answer that is not a list is a failure, no longer an empty list. Errors of the local notification plugin's permission request are no longer swallowed. The page of `make:notifications` reports a failed load. See [migration](docs/migration/v-next.md#notification-failures).
- Breaking: `NimvelloController.run` returns a `Result<T>` and no longer `T?`, and `rethrowError` is removed. `error` and `clearError` are replaced by `failure` (a `NimvelloFailure`) and `clearFailure`, and `errorMessage` and the reported text are the translated text of the failure's kind, never what was thrown. `NimvelloConfig.errorFormatter` takes the failure and may return `null`. Controllers from `nimvello new` and `make:module` return the `Result`. See [migration](docs/migration/v-next.md#controller-failures).
- Breaking: `MediaAttachment.errorMessage` is replaced by `failure`, a `NimvelloFailure`. Denied access to the camera or the photos throws `MediaPermissionDeniedException`, a `MediaPickerException`. `MediaUploadException` implements `FailureSource`, so `run(uploadAll)` reports the kind of the first failed upload. See [Media](docs/migration/v-next.md#media).
- Breaking: `LaravelMediaAdapter(dio: ...)` throws an `ApiException` for a failed request, like the adapter without `dio:`, and no longer the `DioException`. A lost connection, a timeout, a 401 or a 422 is then that failure and not an `UnexpectedFailure`. `ApiException.fromDio` is the mapping, for a `Dio` of your own. See [migration](docs/migration/v-next.md#http-client).
- Fixed: `make:module --form` on a small module whose controller does not return `Result` stops instead of writing a form page that does not compile.
- Fixed: of overlapping `run()` calls, the first to end no longer turns `loading` off.
- Breaking: `ApiException`, `SecureStorageException`, `StorageException` and `AuthSessionEndedException` implement `FailureSource`, so a class of your own that implements `ApiException` adds `toFailure` and `isTimeout`. `nimvello_core` now exports `Result`, `Success`, `Failed` and the `NimvelloFailure` cases, names that can clash with your own. See [migration](docs/migration/v-next.md#typed-failures).
- Breaking: test doubles are only in the `testing.dart` library of their package. `nimvello_desktop.dart` no longer exports the fake ports, `InMemoryNotificationRepository` is now `FakeNotificationRepository`, and `InMemoryLocalNotificationAdapter` is now `FakeLocalNotificationAdapter`. Without a local notification adapter, `Nimvello.boot` uses `NoopLocalNotificationAdapter`, which keeps nothing. See [migration](docs/migration/v-next.md#test-doubles).
- Breaking: there is one local notification API, `LocalNotificationAdapter`. `NimvelloNativeNotifications`, `FlutterLocalNotificationsNativeAdapter`, `FakeNativeNotifications`, `NativeNotificationsCompat` and their models are removed. `show` and `Nimvello.notify.showLocal` take `id`, `actions` and `silent`, action presses arrive in `Nimvello.notify.localActions`, and `LocalNotificationTapSource` is replaced by `LocalNotificationActivationSource`. A tap or press on another user's local notification is dropped. The payload key `veloraId` is now `nimvello_id`. See [migration](docs/migration/v-next.md#local-notifications).
- Fixed: on Windows, pressing a notification button lost the notification's id and payload, and a tap on the notification was reported as an action.
- Breaking: `NotificationService` is now an interface and the type of `Nimvello.notify`. `NimvelloNotify` is the implementation, and `Nimvello.boot` registers it once, under `NotificationService`. Code that constructed or extended `NotificationService` uses `NimvelloNotify`; `Get.find<NimvelloNotify>()` no longer finds it. See [migration](docs/migration/v-next.md#notification-service).
- Breaking: `EnvService` and `NimvelloEnvPlugin` are removed from `nimvello_env`, which is now a plain library without `nimvello_core` and `get`. Call `await NimvelloEnv.load()` before `Nimvello.boot()` and read through `NimvelloEnv`. `nimvello install nimvello_env` adds the dependency and prints the steps. See [migration](docs/migration/v-next.md#environment).
- `PermissionService` is now an interface. What `Nimvello.boot` registers is an `AuthPermissionService`; code that constructed or extended `PermissionService` has to use that. `Nimvello.permission` no longer has `auth` or the `GetxService` members. See [migration](docs/migration/v-next.md#permissions).
- The desktop permissions of the operating system are `OsPermissions`, at `NimvelloDesktop.osPermissions`, so that they aren't confused with `Nimvello.permission`. A failing platform call throws `OsPermissionException` instead of answering `unsupported` or `false`. See [migration](docs/migration/v-next.md#permissions).
- The minimum toolchain is Flutter 3.50.0 / Dart 3.14.0.
- `DesktopService` has two new members, `alwaysOnTop` and `setAlwaysOnTop`; a class that implements it adds them. See [Desktop](docs/migration/v-next.md#desktop).
- `NimvelloNav` is an `abstract interface class` and no longer a `GetxService`: implement it, with `isReady`, instead of extending it. A notification tap waits for `isReady`, so a navigation of your own gets the tap that launched the app. `Nimvello.nav.guard`, `authOnly` and `guestOnly` are removed; use `Nimvello.guard`, `Nimvello.authOnly` and `Nimvello.guestOnly`. Without a mounted navigator, `Nimvello.nav` throws a `NavigationException` instead of doing nothing (or throwing a `String`). A test without widgets that reaches it needs `Nimvello.testBoot(nav: FakeNav())`. See [Navigation](docs/migration/v-next.md#navigation).
- Breaking: `nimvello` no longer depends on `nimvello_media`, which is now an optional plugin (`nimvello install nimvello_media`). `Nimvello.media`, `boot(media:)`, `testBoot(media:)` and the media exports of `nimvello.dart` and `testing.dart` are removed: use `NimvelloMediaPlugin`, `NimvelloMedia.picker` and the imports of `nimvello_media`. `LaravelMediaAdapter` moved to `nimvello_media`. A failed pick throws a `MediaPickerException`. See [Media](docs/migration/v-next.md#media).
- `Nimvello.storage` is a `NimvelloStorage`, and `boot`, `testBoot` and `AuthService` take one. `StorageService` implements it. See [Storage](docs/migration/v-next.md#storage).
- Pages from `nimvello new` and `make:module` move between pages with `Nimvello.nav` and ask before a delete with `Nimvello.feedback.confirm`. Generate them in an app whose `MaterialApp` has `navigatorKey: Get.key` and whose `Nimvello.boot` gets `feedback:`, as `nimvello new` writes them; without the key they don't move, and without a presenter a delete throws a `StateError`. A widget test of such a page needs `Nimvello.testBoot(feedback: FakeFeedback(confirms: true))`. Pages that already exist keep working. The form page of `make:module --form` without `--crud` now has a route in `app_router.dart` too: `/<name>/create`, or `/<name>/form` in a `--full` module.
- A failing secure storage throws a `SecureStorageException` from every `StorageService` operation on it, instead of the platform's error. Code that catches `PlatformException` there has to catch this one.
- A request with `userScoped: false` is sent without the stored token, and `AuthService.token()` is `null` without a session.
- Offline writes saved by an earlier version belong to the stored user, also when their session could not be restored.

### Added

- `AuthService.session` and `attempt`, and `SessionHandle.commit`, which runs a write only while its session is open. See [Reading session state](docs/auth.md#reading-session-state).
- `NimvelloFailure`, a sealed class that says why an operation failed, `FailureSource`, and `Result<T>` in `nimvello_core`, exported by `nimvello` too. `ApiException.isTimeout`. See [Failures and results](docs/packages/core.md#failures-and-results).
- `nimvello_desktop`: the user can pin the window above other windows, with `DesktopService.setAlwaysOnTop`, `alwaysOnTop`, `AlwaysOnTopButton` and `TitleBarFrame(showAlwaysOnTopButton: true)`. The choice is restored at the next launch. See [Always on top](docs/packages/desktop.md#always-on-top).
- `nimvello_media`: on Windows, the file dialog is owned by the window in front when it opens. After a click in the app that is the app window, so the dialog opens above it, also when it is always on top.
- `FakeNav` and `NavCall` in `package:nimvello/testing.dart`, `Nimvello.boot(nav:)` and `testBoot(nav:)`, and `arguments` and `parameters` on `Nimvello.nav`.
- `ApiClient`, the contract of `Nimvello.api`, and `FakeApiClient` in `package:nimvello_http/testing.dart` and `package:nimvello/testing.dart`. Install it with `Nimvello.testBoot(api:)`; `Nimvello.boot(api:)` takes any client. `ApiRepository` and `LaravelMediaAdapter` (now in `nimvello_media`) take one as `api:`. `ApiResponse.body` is the whole decoded answer, and `addInterceptor` ignores an interceptor that the client already has.
- `NimvelloStorage`, the storage contract, `StorageException`, and `FakeStorage` in `package:nimvello/testing.dart` and `package:nimvello_storage/testing.dart`.
- `nimvello_media`: `NimvelloMediaPlugin`, `NimvelloMedia.picker`, the `MediaPicker` contract, and `FakeMediaPicker` and `FakeUploadAdapter` in `package:nimvello_media/testing.dart`.
- `MediaPickerException` and `MediaUploadException`.
- `Nimvello.boot(notify:)`, `Nimvello.testBoot(notify:)` and `FakeNotificationService` in `package:nimvello/testing.dart`. See [Testing notifications](docs/notifications.md#testing).
- `Nimvello.boot(permission:)`, `Nimvello.testBoot(permission:)` and `FakePermissionService` in `package:nimvello/testing.dart`. `FakeOsPermissions` in `package:nimvello_desktop/testing.dart`.
- `nimvello new` writes a `README.md` for the app, `make:module --offline` prints what the server has to do, and `nimvello doctor` checks the Linux build tools.
- `MaterialFeedbackPresenter` in `package:nimvello/material.dart` and `FakeFeedback` in `package:nimvello/testing.dart`. `nimvello new` and the examples use the shipped presenter. An app generated earlier keeps working; to switch, delete its `MaterialFeedback` class, `messengerKey` and `scaffoldMessengerKey`, import `package:nimvello/material.dart`, pass `feedback: const MaterialFeedbackPresenter()`, and keep `navigatorKey: Get.key`. `nimvello` now depends on `material_ui`. One difference from the old generated class: `confirm` before the app's navigator is mounted throws a `StateError` instead of answering `false`.
- `SecureStorageException` and `AuthService.secureStorageError`. See [When secure storage is unavailable](docs/auth.md#when-secure-storage-is-unavailable).
- `AuthDriver` for sign-in without a token API, such as SIP REGISTER. `TokenApiAuthDriver` is the default, and stored sessions are restored as before. See [Custom drivers](docs/auth.md).
- Connection status (`link`, `status`, `statusStream`), session end from the driver through `AuthSink`, multi-step sign-in, `FakeAuthDriver` and `NoAccessControl`. `apiBaseUrl` is optional.
- `NimvelloPlugin.afterFirstFrame`, `Nimvello.ready`, `boot(afterFirstFrame:, deferStartup:)`. See [Performance](docs/performance.md).
- Default, configurable HTTP timeouts and `trustedOrigins` on `NimvelloConfig` and `ApiHttpClient`, and `ApiException.cause`.
- Byte-based attachments and uploads, so picked files upload on web. `RealtimePoller.onError`.
- Overridable strings for `ResponsiveDataTable` and `InlineAlert`, and `OverlayWindowSurface` is exported.
- `nimvello new` themes the Android, iOS and web launch screens and prints startup timings in debug and profile.
- `NimvelloOfflinePlugin(idempotencyHeader: ...)` renames the `Idempotency-Key` header or turns it off, for a server whose CORS rules don't allow it.
- `ApiHttpClient.withRequestOptions` and `requestPathExtra`.
- `DbMigrationContext.hasColumn` and `addColumnIfMissing` let a migration run again against a partly upgraded database. See [Retry-safe schema changes](docs/packages/db.md#retry-safe-schema-changes).
- `nimvello_app_updates` can download and install an update in separate steps, with progress, on Google Play and the Microsoft Store: `download`, `install`, `state`, `StagedUpdateAdapter` and `UpdateMarkerStore`. See [Download first, install later](docs/packages/app-updates.md#download-first-install-later).
- `nimvello_app_updates`: `downloadReady` now comes from `state`, so it can emit on Windows and for custom staged adapters. `update` returns `deferred` while a download or install is running.
- `nimvello_app_updates`: fixed a possible crash when a Windows app quits.
- `nimvello_app_updates`: `check()` now ends a `pending` or `downloading` phase whose download finished or failed unheard.
- The `nimvello_desktop` session ledger detects a Windows shutdown, restart or sign-out and records `ExitIntent.systemShutdown`, or `updateRestart` when an installer closes the app. See [Session ledger](docs/packages/desktop.md#session-ledger).
- `DesktopEventType.sessionEnding`. An exhaustive `switch` over `DesktopEventType` needs a case for it.
- On Windows, the messages of a session end no longer hide the window or quit the app. A `WM_CLOSE` that cannot be refused now quits in order, even with `closeToTray`, and records `userQuit`. A custom `WindowPort` gets this by implementing `ForcedClosePort`.

### Fixed

- A preference that the platform could not write or remove is no longer reported as written or removed, and a logout deletes the token also when the stored user stays.
- `nimvello install` no longer says that it wired a plugin when it could not. `make:module --crud` no longer changes `lang/` when it keeps a module, a malformed language file, also one that is not UTF-8, stops `make:module`, `make:auth` and `make:lang` before anything changes, and `make:agents --dry-run` writes nothing.
- In an app from `nimvello new`, `Get.currentRoute` and `Get.arguments` stayed empty, so `Nimvello.nav.to` and `off` pushed the open route again. In an existing app, change `navigatorObservers: [GetObserver()]` in `main.dart` to `[GetObserver(null, Get.routing)]`. `to` and `off` then return `null` for the route that is already open. That includes the route a guest asked for while the login page stands in for it: after your own sign-in code, use `offAll`.
- `nimvello make:auth` no longer advises `Nimvello.authOnly` without saying that it needs `GetPage` routes in a `GetMaterialApp`.
- A Linux app without a keyring no longer aborts at start. `nimvello new` links the system's unwinder first; existing apps add one line, which `nimvello doctor` prints. See [Linux](docs/packages/desktop.md#linux-and-windows).
- With `allowInsecureFallback`, `StorageService.clear()` keeps the secure values and the token that are stored in the preferences, and a `remove` or `removeSecure` that the platform refused fails again when it is retried.
- An app whose secure storage can't be read now boots signed out and keeps what is stored, instead of failing in `boot()`.
- A request whose token can't be read fails with an `ApiException` instead of never completing.
- Security: when somebody else signs in while a user is still stored without a session, the logout hooks run first, so that the stored user's data is cleared.
- Security: the bearer token is only sent to the API's origin and origins you trust.
- `nimvello_db` updates rows in place, so a pull or cache refresh no longer deletes cascading child rows or local-only columns. Table names are quoted.
- A `boot()` that fails can be retried. A push tap that launched the app is no longer dropped, and local notification taps route.
- A logout or a newer sign-in cancels a sign-in that still runs, which then throws `AuthCancelledException`. A sign-in that can't be stored is signed out again, and a session that the server ends during another sign-in is ended.
- A late `me()` reply can't revive a session. Feature flags are resynced after `me()`, and login keeps app-enabled flags.
- `RetryInterceptor` no longer repeats writes. Bad responses become `ApiException`.
- Paginated controllers no longer load a page twice or ignore `reload()`. `ApiRepository` rejects replies without a record and encodes ids.
- Desktop overlay, quit, paste and hotkey reliability. Adaptive layout, theme copy and RTL fixes in `nimvello_flutter_ui`.
- `uploadAll()` waits for running uploads, and realtime no longer closes for good after a short outage.
- `nimvello new` no longer overwrites an existing project, `make:notifications` output compiles, and other generators keep files you changed.
- `nimvello_lints` has fewer false positives. CI fails on analyzer warnings and builds the web examples.
- `nimvello_desktop` on Windows no longer keeps the process running after its windows close. The global hotkey worker waited in `GetMessage`, where the engine cannot stop it, so shutdown never finished.
- `nimvello_desktop` on Windows no longer unregisters a channel handler while the engine is being destroyed, which could crash the app at exit. It replaces the `power_state_monitor` dependency, which did the same, with its own handling of `WM_POWERBROADCAST`. Flutter removes that plugin from `windows/flutter/generated_plugins.cmake` and `generated_plugin_registrant.cc` on the next build; commit those files.

### Breaking

- `FcmPushAdapter` is removed. Use `FcmAdapter` from `nimvello_fcm`, or implement `PushAdapter` yourself. See [Push notifications](docs/migration/v-next.md#push-notifications).
- `Nimvello.api` returns an `ApiClient`, not a `NimvelloApiService`, and `ApiHttpClient.uploadFile` is now `upload`, which returns a typed `ApiResponse<T>` instead of a map. See [HTTP client](docs/migration/v-next.md#http-client).
- `InMemoryStorage` is removed; tests use `FakeStorage`. A preference write that fails, and `getJson` of something that is no JSON object, throw a `StorageException`, and so do `StorageService.init()` and `initialize()` when the preferences cannot be opened, instead of the platform's error. A plugin that looked up `StorageService` in its context looks up `NimvelloStorage`. See [Storage](docs/migration/v-next.md#storage).
- Media: a failed pick throws `MediaPickerException` instead of returning `null` or `[]`, and `rethrowErrors` is gone. `uploadAll` throws `MediaUploadException` instead of `StateError`. `AttachmentsMixin.uploadAdapter` has no default and `MockUploadAdapter` is gone. `MediaService` implements the `MediaPicker` contract, and `UploadAdapter` can only be implemented, not extended. See [the migration](docs/migration/v-next.md#media).
- `nimvello make:module` refuses to run outside an app: the current directory needs a `pubspec.yaml` with `nimvello` in `dependencies`. Run it from the app's root; add the dependency if it is missing.
- `boot()` returns before notifications, auth resume and plugin background work; await `Nimvello.ready` after `runApp`. A class that `implements NimvelloPlugin` must add `afterFirstFrame`. A direct `boot()` in a test or background isolate needs `deferStartup: false`.
- `nimvello_db` opens and migrates on the first query. Pass `eagerOpen: true` to open during boot.
- `login()` takes `Object`. A class that overrides `login(Map)` or implements `AuthService` needs updating.
- HTTP requests now time out, except that a `ResponseType.stream` response has no receive timeout, and writes are retried only when they opt in.
- `RealtimeConnection.maxAttempts` is `int?` and unlimited by default.
- Logout waits at most 20 s per hook. `init()` deletes a token that has no stored user. `initForUser` takes a `prompt` argument.
- `nimvello new` needs `--force` in an existing project and rejects reserved names. `make:notifications` writes different files. `make:module` and `install` reject unknown arguments.
- `nimvello_db` runs every migration step in a transaction together with its `PRAGMA user_version`, so a failed or interrupted upgrade resumes at the last completed step. A migration that uses `VACUUM`, `PRAGMA journal_mode`, `PRAGMA foreign_keys`, or its own `BEGIN` must override `DbMigration.transactional` to return `false`. A class that `implements DbMigration` instead of extending it must add the getter. See [Failed and interrupted migrations](docs/packages/db.md#failed-and-interrupted-migrations).

## 0.1.0

The first release on pub.dev, with 11 packages. All packages in this repository now share one version.

### Breaking

- The optional UI package is now `nimvello_flutter_ui`. Update the dependency name, Dart import to `package:nimvello_flutter_ui/nimvello_flutter_ui.dart`, and CLI install command. The former name is used by a separate project on pub.dev.
- `nimvello_lints` now uses Dart's native analyzer plugin API. Existing projects should move the plugin configuration to the top-level `plugins` section and remove the legacy `custom_lint` dependencies. See [the migration guide](docs/migration/v-next.md#analyzer-configuration).

- Custom `NimvelloDesktopWindowPort` and `NimvelloDesktopService` implementations must implement title bar style and window button visibility setters; custom `NimvelloDesktopService` implementations must also implement `titleBarTheme` and `titleBarListenable`.
- Custom `DesktopService` implementations must implement `previousSession` and `recordExitIntent`, and accept `{ExitIntent? intent}` on `quit`.

- Core visual APIs, feedback renderers, theme service, permission widgets, responsive helper and attachment widgets were removed; `run(showErrorToast:)` is now `run(reportError:)` and `showLoader` was removed. Apps own presentation through `FeedbackPresenter`. `nimvello_flutter_ui` now uses native widgets, `ThemePreset`, `DesignTokens`, `StatusColors`, and renamed composite components. The complete removed and renamed API list and replacements are in [the migration guide](docs/migration/v-next.md).
- Removed `NimvelloApp`, `ThemeService`, core `NimvelloTheme`, `Nimvello.toast`, `Nimvello.dialog`, `Nimvello.loader`, `NimvelloToast`, `NimvelloDialog`, `NimvelloLoader`, `Can`, `Responsive`, `NimvelloResponsive`, `NimvelloResponsiveContext`, `NimvelloEmptyState`, `NimvelloErrorView`, `NimvelloFormField`, `NimvelloLoadingButton`, `NimvelloLoadingOutlinedButton`, `NimvelloAttachmentChip`, `NimvelloAttachmentStrip`, and `NimvelloAttachmentPickerSheet`.
- Removed UI `NimvelloButton`, `NimvelloButtonVariant`, `NimvelloButtonSize`, `NimvelloTextField`, `NimvelloCard`, `NimvelloCheckbox`, `NimvelloSwitch`, `NimvelloRadioGroup`, `NimvelloRadioOption`, `NimvelloSelect`, `NimvelloSelectOption`, `NimvelloChip`, `NimvelloBadge`, `NimvelloBadgeStyle`, `NimvelloAvatar`, `NimvelloDivider`, `NimvelloTooltip`, `NimvelloDialog`, `NimvelloBottomSheet`, `NimvelloToast`, `NimvelloNavRail`, `NimvelloNavBar`, `NimvelloTabs`, `NimvelloStepper`, `NimvelloStep`, `NimvelloStepState`, `NimvelloProgress`, `NimvelloListTile`, `NimvelloScaffold`, `NimvelloSectionHeader`, `NimvelloPagination`, `NimvelloWizard`, `NimvelloMasterDetailShell`, and `NimvelloStatusStrip`.
- Renamed `NimvelloThemePreset` to `ThemePreset`, `NimvelloTokens` to `DesignTokens`, `NimvelloStatus` to `StatusTone`, `NimvelloStatusColors` to `StatusColors`, `NimvelloAdaptiveShell` to `AdaptiveShell`, `NimvelloShellBreakpoint` to `ShellBreakpoint`, `NimvelloNavDestination` to `ShellDestination`, `NimvelloDataTable` to `ResponsiveDataTable`, `NimvelloDataColumn` to `ResponsiveDataColumn`, `NimvelloSortState` to `TableSortState`, `NimvelloSkeleton` to `Skeleton`, UI `NimvelloEmptyState` to `EmptyState`, and `NimvelloAlert` to `InlineAlert`. Removed `buildNimvelloTheme`, UI `NimvelloTheme`, `nimvelloTextTheme`, `NimvelloTokensContext`, `context.nimvelloTokens`, and `NimvelloStatusResolver`.
- `NimvelloFormController` now extends `NimvelloController`, so it has `loading`, `error` and `run()`, plus `formKey`, `rules()` and `validateForm()`. Remove your own `loading` or `error` from a form controller, and rename other members with these names.
- `nimvello new` runs `flutter create` for Android, iOS, and web, then `flutter pub get`, so the app is ready to run. Scripts that only want the app files pass `--no-platforms --no-pub-get`.
- A 401 answer to a user-scoped request now ends the session and opens the login route. Apps whose API answers 401 for other reasons set `AuthConfig(endSessionOnUnauthorized: false)`, or send those requests with `userScoped: false`. See [When the token expires](docs/auth.md#when-the-token-expires).
- **Toolchain baseline raised to Flutter 3.47.0 / Dart 3.13.0** for every package, example, and generated app (`sdk: ^3.13.0`, `flutter: '>=3.47.0'`). Older SDKs are unsupported; there is no compatibility path. See `docs/toolchain.md`.
- Dependency lines moved to new majors: `file_picker` 13, `flutter_secure_storage` 11, `connectivity_plus` 7, `firebase_core` 5, `firebase_messaging` 17, `flutter_local_notifications` 23, `flutter_timezone` 5, `timezone` 0.11. Apps that use these plugins directly must move to the same lines.

### Changed

- `nimvello install` refuses a package that is not on pub.dev yet in an app from pub.dev. Apps that take Nimvello from Git can still install every package. See [Install a plugin package](docs/scaffolding.md#install-a-plugin-package).
- `NimvelloPackageInstall.constraint` is removed; every package has `nimvelloPackageConstraint`.

- `nimvello make:module` takes the fields of the records: `make:module expenses --offline name amount:number spent_on:date note:text:nullable` writes them into the model, the form, the list, the details page, the `lang/` files, and for an offline module the migration and the test. Without fields the output is the same as before. See [Fields](docs/scaffolding.md#fields).

- In an app with `lang/en.json`, the pages of `nimvello make:auth` and `make:module` read their texts from `lang/` instead of having them in plain English, so a second language needs no change in the pages. Existing modules stay as they are. See [Texts of generated pages](docs/localization.md#texts-of-generated-pages).

- `nimvello_desktop` now has a native Windows plugin. Flutter adds it to `windows/flutter/generated_plugins.cmake` and `generated_plugin_registrant.cc` on the next build; commit those files.
- `nimvello make:module` writes fewer files. `make:module posts --crud` makes a module file with its routes, a model, a repository, a controller, and index, show, and form pages: 7 files and a test instead of 11 and a test. The form page creates and edits, and `--form` adds it to a module without `--crud`. The service and the data source, which only passed calls on, are left out; `--full` writes them as before. A module made by an earlier version keeps its layout when you run the command again. See [Scaffold a CRUD module](docs/scaffolding.md#scaffold-a-crud-module).
- An unknown command now suggests the closest command name.
- `nimvello doctor` prints the required and detected Flutter/Dart versions and warns when either is missing or below the baseline.
- `nimvello new` generates apps with the baseline `environment` constraints.
- `nimvello new` adds `nimvello_cli` as a dev dependency of the generated app, so `dart run nimvello_cli …` works from the app root.
- CI on pull requests now analyzes and tests only affected packages, in parallel, instead of every package on every PR.
- CI pins Flutter 3.47.9, rejects older toolchains, checks formatting, resolves every package from a clean checkout with enforced lockfiles, and now also tests `nimvello_cli` and `nimvello_lints`.

### Fixed

- `nimvello install nimvello_db` followed by `nimvello install nimvello_offline` left an app from Git that couldn't be resolved, so nothing ran. The CLI now also writes a `dependency_overrides` entry for a package that other Nimvello packages use too. In an app that has the problem, delete `nimvello_db` from the pubspec and install it again. The command now exits with 1 when `pub get` fails.
- `nimvello make:migration` always wrote version 1. It now takes the next free version, starting at 2, and adds the migration to the app's database.

- A new app no longer sends `GET /notifications` after every login. `nimvello new` leaves notifications off, and `nimvello make:notifications`, `install:push`, and the push packages turn them on.

### Added

- `nimvello make:module notes --offline` writes a CRUD module that works without a connection: the table, a repository that saves on the device first, and pages that sync with the server. See [A module that works offline](docs/scaffolding.md#a-module-that-works-offline).

- `OfflineFirstRepository.pull()` makes the local table match the server, and `store()` adds a UUID to a record without an id. `NimvelloOfflinePlugin(onRejected: ...)` receives a queued write that the server refuses. `OfflineRequestQueue.flush()` now waits for a replay that is already running. `DbTable.replaceAll()` and `NimvelloDbPlugin.inMemory()` are new too. See [nimvello_offline](docs/packages/offline.md).

- `nimvello install nimvello_db` copies the two files that the database needs in a browser into `web/`.

- Forms: `controller.rules('email', 'required|email|max:255')` validates a form field with Laravel-style rules, `validateForm()` checks the form, and `run()` shows the messages of a 422 answer under their fields. `NimvelloValidator.rules()` gives the same validator without a controller. The login form from `make:auth` and the create and edit pages from `make:module --crud` use it. See [Forms](docs/forms.md).

- `nimvello_flutter_ui` adds `DateFormField`, `CheckboxFormField` and `SwitchFormField`, which show their error like a `TextFormField`. See [Form fields](docs/packages/ui.md#form-fields).

- A new app needs no checkout of this repository. `nimvello new` takes the packages from the Git repository that the CLI was activated from. See [Build your first app](docs/first-app.md).

- `FcmAdapter` and `LocalNotificationsAdapter` are plugins: pass them in `plugins: [...]` like every other package, or let `nimvello install` do it. `pushAdapter:` and `localAdapter:` still work. An adapter that can't start no longer stops the other notification parts. See [Plugins](docs/plugins.md#notification-adapters-are-plugins-too).

- `ApiRepository<T, ID>` lists, shows, stores, updates, and deletes the records of a REST resource. A repository needs only an endpoint and a `fromJson`. See [REST resources](docs/api-client.md#rest-resources).

- `nimvello make:auth` finishes the login of a generated app: it registers `/login`, shows it to guests in place of every other route, continues to that route afterwards, and adds a logout button and tests. It keeps existing files, and the form no longer starts with sample credentials. See [Scaffold auth](docs/scaffolding.md#scaffold-auth).

- `nimvello_offline` keeps unsent writes when a token expires. They are sent when the same user signs in again, also after a restart, and dropped when somebody else does. `AuthConfig.userIdExtractor` names the user when the model has no `id` or `uuid`. See [When the token expires](docs/packages/offline.md#sessions-and-logout).

- The login route receives a `SessionExpired` with the page that was open when a token expired, and the login page from `make:auth` continues there. A page that was opened with arguments isn't kept, so the app continues on its start route. `ApiException.sessionEnded` marks requests whose session is over; `run()` no longer reports them. `AuthService.sessionExpired` tells an expired session from a logout, and `ApiHttpClient.onUnauthorized` receives a rejected token.

- Apps can be translated. Texts are in `lang/<locale>.json`, `NimvelloConfig(locales: ['en', 'bn'])` loads them, `'posts.created'.trans({'name': 'Ada'})` reads them, and `Nimvello.setLocale('bn')` switches the language and remembers it. The validator's default messages can be translated too. New apps start with `lang/en.json`, and `nimvello make:lang bn` adds a language. Apps without `locales` work as before. See [Localization](docs/localization.md).

- `Nimvello.actingAs(user)` signs a user in for tests, after `Nimvello.testBoot()`.

- `nimvello_realtime` adds an injected recovery client with ordered history delivery, bounded stable-ID deduplication, lifecycle fencing, and checkpoints after accepted history events; the existing connection remains the sole transport/retry owner.

- `nimvello_desktop` covers the time before the first frame on Windows. With four calls in the runner, a second launch hands over its arguments without starting an engine, a slow start shows a small native window instead of nothing, launches at login stay hidden, and a failed start offers to try again or exit. `DesktopStartup` sets the stage text from Dart. Runners without these calls keep `windows_single_instance`. In every runner, window calls now go to the window that holds the Flutter view, instead of the window that is in front. See [Windows startup](docs/packages/desktop.md#windows-startup).

- `nimvello_desktop` can record how a session ends. Set `DesktopConfig.sessionLedger` and read `NimvelloDesktop.previousSession` on the next launch: a recorded exit has its intent, and anything else is reported as ended for an unknown reason. See [Session ledger](docs/packages/desktop.md#session-ledger).

- `nimvello_desktop` adds `DesktopRailLayout`, a fixed navigation rail beside a full-height body. It fills the window and scrolls when needed without `IntrinsicHeight`, so a resize does not lay the rail out again. See [Rail layout](docs/packages/desktop.md#rail-layout).

- `Nimvello.boot(timer: BootTimer())` measures startup: storage, session restore, notifications, each plugin, and the app's own steps. Read the result from `Nimvello.bootReport` or receive it through a `BootObserver`. Reports carry fixed outcomes and error codes, never exception messages. See [Measure startup](docs/packages/core.md#measure-startup).

- `nimvello_db` takes a `location`: `DbLocation.applicationSupport` stores the database in the app's private data directory, and `DbLocation.documents` stays the default for existing callers. `nimvello install nimvello_db` wires new apps to `applicationSupport`, and `nimvello install` leaves `main.dart` alone when it already creates the plugin, with any arguments. See [where the database file lives](docs/packages/db.md#where-the-database-file-lives).

- `nimvello_desktop` supports title bar style and native window button visibility configuration and runtime updates, plus an opt-in Windows 10 Flutter-rendered caption fallback (`NimvelloDesktopConfig.titleBarFallback`, `NimvelloTitleBarFrame`, and `NimvelloDesktopCapabilities.titleBarCaptionMode`) when native `DWMWA_CAPTION_COLOR` is unsupported.
- `nimvello_desktop` adds a generic, non-activating floating overlay / HUD port (`OverlayHudPort`, `OverlayHudAdapter`, `OverlayHudState`, `OverlayHudConfig`, `FakeOverlayHudPort`) for Windows (`WS_EX_NOACTIVATE` / `WS_EX_TOPMOST`) and macOS (`NSPanel` with `NSWindowStyleMaskNonactivatingPanel`, `NSFloatingWindowLevel`, and `CanJoinAllSpaces` / `FullScreenAuxiliary`).

- `nimvello search`, `nimvello component`, `nimvello docs`, and `nimvello manifest`: look up components, guides, packages, and commands from the versions a project has installed. Each takes `--json` and prints a versioned envelope; failures carry stable `ERR_*` codes. See `docs/agent-tooling.md`.
- `nimvello make:agents` writes a managed lookup section into `AGENTS.md`; `nimvello new` includes it, and `nimvello doctor` warns when it is out of date.
- `nimvello_flutter_ui` Layer 7: `NimvelloDataTable` (typed columns, selection, sort, row actions, loading/empty/error, compact card layout, keyboard row navigation) with `NimvelloPagination`; `NimvelloStepper` and `NimvelloWizard`; `NimvelloAdaptiveShell`, `NimvelloMasterDetailShell`, and `NimvelloStatusStrip`. All controlled and state-management independent.
- UI gallery: a data/flows section and a resizable desktop scenario.

### Removed

- `packages/nimvello` no longer declares `equatable` or `intl`; neither was imported. Apps that relied on getting them transitively must declare them.

### Docs

- The API client guide named a field `ApiException.validationErrors`; it is `errors`.
- `docs/adr/0001-package-graph.md`: inventory of `packages/nimvello` and the proposed package graph for splitting it. Proposal only; no code moved.

- Documentation synced with shipped code: `nimvello_flutter_ui` Layers 4–6, all six installable packages, CLI commands, the `.ai/` files, and package READMEs. `nimvello.md` is marked historical.
- `tool/check_docs.sh` fails CI when docs drift from the CLI command registry, the installable-package registry, `packages/nimvello_flutter_ui/components.json`, the SDK baseline, or when a local link or documented path is broken.
- `nimvello help` now prints each command's summary and the installable packages.

### Fixed

- `nimvello_local_notifications` starts on Linux, where the plugin refused to without its settings, and no longer reads `dart:io`'s `Platform` on web. On web, that failure also kept push messages from starting. Linux and browsers can't schedule notifications.
- `nimvello new --platforms=macos` gives the app network access. Flutter's macOS template runs it in a sandbox without. See [Build a Nimvello app for desktop](docs/packages/desktop.md#build-a-nimvello-app-for-desktop).
- Logging out no longer hangs on a server that doesn't answer: the local session ends after 10 seconds. A login that starts meanwhile waits, so the running logout can't clear the new session.
- `NimvelloMediaService.pickMultiImage` awaits inside its `try`, so a failure while reading a picked file's size honours `rethrowErrors` instead of escaping the handler.

## 0.0.1

- Initialized Nimvello monorepo.
- Added runtime package, CLI package, and starter app skeleton.
