# Next major migration

Core is UI-agnostic. Register a `FeedbackPresenter` (the shipped `MaterialFeedbackPresenter` or your own) with `Nimvello.boot(feedback: ...)`; `Nimvello.feedback` exposes it. Without one, messages are ignored and confirmation throws. See [architecture](../architecture.md).

| Removed or renamed | Replacement |
|---|---|
| `NimvelloApp` | App-owned `GetMaterialApp` or another root |
| `ThemeService`, the earlier core `NimvelloTheme` | `Nimvello.theme` for the mode and app-owned `ThemeData`; see [theme mode](#theme-mode). The core `NimvelloTheme` of today is the contract of `Nimvello.theme` |
| `Nimvello.toast`, `Nimvello.dialog`, `Nimvello.loader`, `NimvelloToast`, `NimvelloDialog`, `NimvelloLoader` | `Nimvello.feedback` with an app presenter; render loading from controller `loading` |
| `run(showLoader: ...)` | Bind the page to `loading` |
| `run(showErrorToast: ...)` | `run(reportError: ...)` |
| Core `NimvelloEmptyState`, `NimvelloErrorView`, `NimvelloFormField`, `NimvelloLoadingButton` | App widgets or native Flutter widgets; use `errors` and `loading` |
| `NimvelloAttachmentChip`, `NimvelloAttachmentStrip`, `NimvelloAttachmentPickerSheet` | App-owned attachment UI; core attachment models and controller remain |
| Permission widgets and `Responsive` | App-owned widgets and layout breakpoints |
| `NimvelloThemePreset`, `NimvelloTheme`, `buildNimvelloTheme` | `ThemePreset`, `ThemePreset.aurora.light()` / `.dark()` |
| `NimvelloTokens`, `context.nimvelloTokens`, `NimvelloTokensContext` | `DesignTokens`, `DesignTokens.of(context)` |
| `nimvelloTextTheme` | App-owned `TextTheme` |
| `NimvelloStatus`, `NimvelloStatusColors`, `NimvelloStatusResolver` | `StatusTone`, `StatusColors`, `StatusColors.of(context)` |
| `NimvelloAdaptiveShell`, `NimvelloShellBreakpoint`, `NimvelloNavDestination` | `AdaptiveShell`, `ShellBreakpoint`, `ShellDestination` |
| `NimvelloDataTable`, `NimvelloDataColumn`, `NimvelloSortState` | `ResponsiveDataTable`, `ResponsiveDataColumn`, `TableSortState` |
| UI `NimvelloEmptyState`, `NimvelloSkeleton`, `NimvelloAlert` | `EmptyState`, `Skeleton`, `InlineAlert` |
| `Can` | Check `Nimvello.permission` in app-owned UI |
| `NimvelloResponsive`, `NimvelloResponsiveContext`, `Responsive` | Flutter `LayoutBuilder` / `MediaQuery` and app-owned breakpoints |
| `NimvelloLoadingOutlinedButton` | `OutlinedButton` driven by `loading` |
| `NimvelloMasterDetailShell`, `NimvelloStatusStrip`, `NimvelloPagination`, `NimvelloWizard` | App-owned layouts and controls |
| `NimvelloStep`, `NimvelloStepState` | Flutter `Step`, `StepState` |
| `NimvelloRadioOption` | App-owned values with Flutter `Radio` |
| `NimvelloButtonVariant`, `NimvelloButtonSize`, `NimvelloBadgeStyle` | Native button and badge styling |

The [native widget table](../packages/ui.md#deleted-wrappers) lists the deleted UI wrappers and their Flutter replacements. Migrate wrapper-specific options and enum values to the corresponding native widget configuration.

## Runtime

`Nimvello` now reads one `NimvelloRuntime`, which `boot()` builds. It is not in GetX until every plugin has registered.

| Before | Replacement |
|---|---|
| A second `boot()` replaced `permission`, `notify` or `feedback` and kept the other services | It throws a `StateError`. Call `await Nimvello.reset()` first |
| `Get.reset()` unbooted the app, such as in `tearDown(Get.reset)` | `tearDown(Nimvello.reset)` |
| `Nimvello.config = ...` | Read-only. Pass the config to `boot()` or `testBoot()` |
| `Nimvello.feedback` answered a no-op presenter before boot | Every service of `Nimvello` throws a `StateError` before boot. A test of a controller that reports messages calls `await Nimvello.testBoot()` first |
| `Get.find` or `Nimvello.x` inside a plugin's `register` | `context.find<T>()` |
| `Get.put` of a framework service after boot changed what `Nimvello.x` answers | `Nimvello.x` keeps what it booted with. Pass a replacement to `boot()` or `testBoot()` |
| A registration of the app's own, made before boot, of a type that boot registers stayed | Boot replaces it |
| `NimvelloContext(config, onRegister: ...)` | `NimvelloContext(config, scope: NimvelloScope())` |

A plugin closes what it opens with `context.onDispose`, and ends work that uses what another plugin closes with `context.onStop`. `Nimvello.reset()` now calls `onClose` on the services that boot registered, and closes the database of `NimvelloDbPlugin` unless you passed the `executor`.

## Notifications plugin

Notifications are no longer part of the umbrella. Add them with `nimvello install nimvello_notifications`, which adds the package and passes `NimvelloNotificationsPlugin()` to `boot()`, then change what the app uses:

| Before | Replacement |
|---|---|
| `package:nimvello/nimvello.dart` for `NotificationService`, `NotificationConfig`, `AppNotification` and the adapter contracts | `package:nimvello_notifications/nimvello_notifications.dart` |
| `package:nimvello/testing.dart` for `FakeNotificationService`, `FakeNotificationRepository`, `FakeLocalNotificationAdapter` | `package:nimvello_notifications/testing.dart` |
| `Nimvello.notify` | `NimvelloNotifications.notify` |
| `NimvelloConfig(notifications: NotificationConfig(...))` | `NimvelloNotificationsPlugin(config: NotificationConfig(...))`. An app that had `enabled: false` only to skip notifications leaves the plugin out |
| `boot(pushAdapter: x, localAdapter: y)` | `NimvelloNotificationsPlugin(pushAdapter: x, localAdapter: y)`. Adapter plugins stay in `plugins:` |
| `boot(onNotificationTap: x)` | `NimvelloNotificationsPlugin(onTap: x)` |
| `boot(notify: x)`, `testBoot(notify: x)` | `plugins: [NimvelloNotificationsPlugin(service: x)]` |
| `BootPhase.notifications` | The plugin's `after_first_frame` measurement, with parent `nimvello_notifications` |
| `testBoot()` gave a disabled notification service | It gives none unless you pass the plugin |

A plugin of your own that reacts to sign-in or to a replaced session uses `context.onSession(SessionHook(...))`.

## Navigation

`NimvelloNav`, the type of `Nimvello.nav`, is now an `abstract interface class`. `NimvelloNav()` still builds the default one.

| Before | Replacement |
|---|---|
| `class X extends NimvelloNav` | `class X implements NimvelloNav`, passed to `Nimvello.boot(nav: X())`. `X` also has `isReady`, which a notification tap waits for |
| `NimvelloNav` as a `GetxService` | It has no GetX lifecycle |
| `Nimvello.nav.guard`, `.authOnly`, `.guestOnly()` | `Nimvello.guard`, `Nimvello.authOnly`, `Nimvello.guestOnly()` |
| `Get.arguments`, `Get.parameters` | `Nimvello.nav.arguments`, `.parameters` (the old calls still work; only these can be faked) |

Without a mounted navigator, `to`, `off`, `offAll` and `back` throw a `NavigationException`. Before, they did nothing in GetX test mode and threw a `String` otherwise. In a test without widgets, boot with `Nimvello.testBoot(nav: FakeNav())`.

## Push notifications

`FcmPushAdapter` is removed from `nimvello_notifications`, and so from `nimvello.dart`. `PushAdapter` and `PushTokenRefreshSource` are unchanged.

### Firebase Cloud Messaging

Use `FcmAdapter` from [`nimvello_fcm`](../packages/fcm.md):

1. Delete the `pushAdapter: FcmPushAdapter(...)` argument of `Nimvello.boot()`. A `pushAdapter:` wins over `plugins:`.
2. Run `nimvello install nimvello_fcm`. It adds the dependency and puts `FcmAdapter()` into `plugins: [...]`, which `boot()` uses as the push adapter.
3. Keep `await Firebase.initializeApp()` before `Nimvello.boot()`. `FcmAdapter` does not call it.

`FcmAdapter` covers token, permission, message, tap and token-refresh handling. It differs from closures of your own in these ways:

- A provisional permission counts as granted.
- It delivers the tap that launched the app. Delete your own `getInitialMessage()` handling.
- There is no `onDispose` callback. Override `dispose()` in a subclass and call `super.dispose()`.

To change a Firebase call, such as to pass a VAPID key on web, give the adapter a client. Keep `firebase_messaging` in your `pubspec.yaml` for this:

```dart
class WebPushClient extends FirebaseMessagingClient {
  @override
  Future<String?> getToken() =>
      // ignore: deprecated_member_use
      FirebaseMessaging.instance.getToken(vapidKey: 'your-vapid-key');
}

// In Nimvello.boot():
plugins: [FcmAdapter(client: WebPushClient())],
```

### Another provider, or your own closures

Implement `PushAdapter` and pass it as `pushAdapter:` of `NimvelloNotificationsPlugin`. Add `PushTokenRefreshSource` if the token can change, so that the new one is registered with your server.

- `provider` is sent to your server with the token. `FcmPushAdapter` always answered `'fcm'`.
- Return the same `onMessage`, `onMessageOpenedApp` and `onTokenRefresh` streams for the life of the adapter. They are read before `init()`.
- A logout calls `dispose()` and the next login calls `init()` again, so don't close those streams in `dispose()`.

## Environment

`nimvello_env` is a plain library. `NimvelloEnvPlugin` and `EnvService` are removed, and `NimvelloEnv` stays.

| Before | Replacement |
|---|---|
| `plugins: [NimvelloEnvPlugin()]` | Delete it, and call `await NimvelloEnv.load()` in `main()` before `Nimvello.boot()` |
| `NimvelloEnvPlugin(asset:, environment:, bundle:)` | `NimvelloEnv.load(asset:, environment:, bundle:)` |
| `NimvelloEnvPlugin(loadIfNeeded: false)` | Delete it |
| `Get.find<EnvService>().get`, `.require`, `.has`, `.all` | `NimvelloEnv.get`, `.require`, `.has`, `.all` |
| `Get.find<EnvService>().environment` | `NimvelloEnv.current` |

The plugin loaded the `.env` files when nothing else had. The app now has to call `load()` itself, after `WidgetsFlutterBinding.ensureInitialized()`. Without it, `get` returns `null` and `require` throws a `StateError`.

Without `asset:`, `load()` skips a file it can't read, and completes with no values when there is none. With `asset:`, a missing file throws. The plugin only logged that error, so catch it around `load()` if the app should start anyway.

If your code took `get` or `nimvello_core` from `nimvello_env`'s dependencies, declare them yourself.

## Desktop

`DesktopService` has two new members. A class that implements it adds them:

| Member | Without pinning support |
|---|---|
| `ValueListenable<bool> get alwaysOnTop` | a `ValueNotifier(false)` |
| `Future<void> setAlwaysOnTop(bool value)` | throw `UnsupportedError` |

A custom `WindowPort` needs no change; it implements `AlwaysOnTopPort` to support pinning. See [Always on top](../packages/desktop.md#always-on-top).

## Media

`nimvello` no longer depends on `nimvello_media`, which is now an optional plugin.
An app that picks or uploads files runs `nimvello install nimvello_media`, and
imports `package:nimvello_media/nimvello_media.dart` in the files that use it.
`boot()` registers no picker by itself.

| Before | Now |
|---|---|
| `Nimvello.media` | `NimvelloMedia.picker`, a `MediaPicker` |
| `Nimvello.boot()` registers the pickers | `Nimvello.boot(plugins: [NimvelloMediaPlugin()])`; the install command writes it |
| `Nimvello.boot(media: picker)` | `Nimvello.boot(plugins: [NimvelloMediaPlugin(picker: picker)])` |
| `Nimvello.testBoot(media: fake)` | `Nimvello.testBoot(plugins: [fake])`, a `FakeMediaPicker` |
| `package:nimvello/nimvello.dart` exports `MediaPicker`, `MediaService`, `MediaAttachment`, `AttachmentStatus`, `PickerConfig`, `AttachmentsMixin`, `UploadAdapter`, `UploadResult`, `MediaPickerException`, `MediaUploadException`, `FileType`, `ImageSource` | Import `package:nimvello_media/nimvello_media.dart` |
| `package:nimvello/nimvello.dart` exports `LaravelMediaAdapter` | Import `package:nimvello_media/nimvello_media.dart` |
| `package:nimvello/testing.dart` exports `FakeMediaPicker`, `FakeUploadAdapter`, `MediaPickRequest` | Import `package:nimvello_media/testing.dart` |
| A failed pick returns `null` or `[]` | It throws a `MediaPickerException`; catch it where the pick starts, such as around `showAttachmentPicker`. A cancelled pick is still `null` or `[]` |
| `MediaService(rethrowErrors: true)`, then `on PlatformException` | `MediaService()`, then `on MediaPickerException`; the platform's error is its `cause` |
| A denied permission looks like any other failed pick | It throws `MediaPermissionDeniedException`, a subclass of `MediaPickerException`; catch it first |
| `MediaAttachment.errorMessage`, the text of what was thrown | `MediaAttachment.failure`, a `NimvelloFailure`: show `failure.message`, log `failure.cause` |
| `copyWith(errorMessage: ...)` | `copyWith(failure: ...)` |
| `uploadAll` throws `StateError` | It throws `MediaUploadException` |
| `LaravelMediaAdapter` throws a plain `Exception` for an answer without a URL | It throws a `MediaUploadException` |
| `AttachmentsMixin` without an `uploadAdapter` uploads to `MockUploadAdapter` | Implement `uploadAdapter`. In tests, use `FakeUploadAdapter` from `testing.dart` |
| `MockUploadAdapter(totalDelayMs: ...)` | `FakeUploadAdapter()` in tests. A demo that needs a delay has its own adapter |
| `Get.find<MediaService>()` | `NimvelloMedia.picker`; take `MediaPicker` in constructors |
| `extends UploadAdapter` | `implements UploadAdapter` |
| `Get.put<MediaService>(...)` before `boot` replaces the picker | The plugin replaces it. Pass your `MediaPicker` to `NimvelloMediaPlugin(picker: ...)` |

`nimvello_media.dart` exports `FileType` and `ImageSource`. A file that also imports its own type of either name adds `hide FileType, ImageSource` to one import, or uses a prefix.

`dio` is no longer a direct dependency of `nimvello`. Your app gets it through `nimvello_http` as before; declare it if your code imports it.

## Analyzer configuration

Move `nimvello_lints` to the top-level `plugins` section in `analysis_options.yaml` and remove the legacy `custom_lint` setup. See [Toolchain baseline](../toolchain.md#analyzer-plugin).

## UI package name

Update your dependency to `nimvello_flutter_ui` and import `package:nimvello_flutter_ui/nimvello_flutter_ui.dart`. Update any git or path dependency to point to `packages/nimvello_flutter_ui`, then run `flutter pub get`. The CLI installs the package with `nimvello install nimvello_flutter_ui`.

## HTTP client

`Nimvello.api`, `AuthService.api`, `TokenApiAuthDriver.api` and `NotificationRemoteDataSource.api` are typed `ApiClient`. Requests compile as before.

| Before | After |
|---|---|
| `Nimvello.api.dio`, `.trustedOrigins`, `.withRequestOptions` | `(Nimvello.api as ApiHttpClient).dio` and so on |
| `Nimvello.api.config`, `.storage` | `(Nimvello.api as NimvelloApiService).config`, or `Nimvello.config` and `Nimvello.storage` |
| `NimvelloApiService service = Nimvello.api;` | `ApiClient service = Nimvello.api;` |
| `uploadFile(path, ...)` returning `Map<String, dynamic>` | `upload<T>(path, parser: ..., ...)` returning `ApiResponse<T>` |
| `Get.put<NimvelloApiService>(client)` to replace the client in a test | `Nimvello.testBoot(api: FakeApiClient())` |

`upload` reads an answer like the other requests: the `parser` gets the value under `data`, or the whole body without that key. An answer that is not a JSON object used to be an empty map; the parser now gets it as it is, and what it throws becomes an `ApiException`. A file that can't be read is an `ApiException` too.

To keep the old map: `(await api.upload(path, filePath: p, parser: (v) => Map<String, dynamic>.from(v as Map))).data!`.

`LaravelMediaAdapter` reads the record from the top level of the answer when that has a URL, else from under `data`; in the second case `UploadResult.meta` is that record and not the whole body. A request that fails is an `ApiException`, also when you pass your own `dio:`, which used to throw its `DioException`: catch `ApiException` there too; see [Media](#media) for an answer without a URL.

`addInterceptor` ignores an interceptor that the client already has.

A class that extends `ApiRepository` now inherits an `api` getter; rename a member of yours with that name.

## Storage

`Nimvello.storage` returns the `NimvelloStorage` contract. `StorageService` is still the implementation on the device, with the same constructor, `init()` and `initialize()`.

| Before | After |
|---|---|
| `StorageService storage = Nimvello.storage;`, or a constructor that takes a `StorageService` from the facade | `NimvelloStorage` |
| `context.find<StorageService>()` in a plugin, `Get.find<StorageService>()` | `context.find<NimvelloStorage>()` in a plugin, `Nimvello.storage` elsewhere. The old lookup still compiles and fails when it runs |
| `InMemoryStorage()`, also `await InMemoryStorage().init()` | `FakeStorage()` from `package:nimvello/testing.dart` |
| `on PlatformException` around a preference write, `StorageService.init()` or `initialize()` | `on StorageException`; the platform's error is its `cause` |
| `getJson(key) == null` to spot a broken or non-object value | `on StorageException` |

A write that the platform answered with `false` passed silently before and throws now. A class of your own that replaces the storage implements `NimvelloStorage`; extending `StorageService` still works.

## Permissions

The methods of `Nimvello.permission` are unchanged. It returns the `PermissionService` interface, which has no `auth` field and no `GetxService` members: use `Nimvello.auth` for the former. `PermissionService` is now an interface: replace `PermissionService(auth: ...)` and `extends PermissionService` with `AuthPermissionService`. Tests can use `FakePermissionService`, see [Permissions](../permissions.md#testing).

In `nimvello_desktop`, the permissions of the operating system are renamed:

| Before | After |
|---|---|
| `NimvelloDesktop.permissions` | `NimvelloDesktop.osPermissions` |
| `DesktopPermissions`, `PermissionPort` | `OsPermissions` (one interface; `DesktopPermissions(port: p)` is just `p`) |
| `DesktopPermission` | `OsPermission` |
| `PermissionStatus` | `OsPermissionStatus` |
| `request(p, openSettingsIfDenied: true)` | `requestOrOpenSettings(p)` |
| `PermissionsAdapter` | `OsPermissionsAdapter` |
| `UnsupportedPermissionPort` | `UnsupportedOsPermissions` |
| `NimvelloDesktopPlugin(permissionPort: ...)` | `NimvelloDesktopPlugin(osPermissions: ...)` |
| `FakePermissionPort` | `FakeOsPermissions` from `package:nimvello_desktop/testing.dart`; `openSettingsResult: false` is `openSettingsFails: true` (settings that don't open) or `supported: false` (no settings) |

`check`, `request` and `openSettings` now throw `OsPermissionException` when the platform call fails or the settings don't open. They answered `unsupported` or `false` before. `unsupported` and `false` now mean only that the platform doesn't have the permission.

`requestOrOpenSettings` is therefore not a plain rename: when the status is `denied` and the settings don't open, it throws and you don't get the status. `request(p, openSettingsIfDenied: true)` returned `denied` then. To keep it, call `request` and `openSettings` yourself.


## Notification service

The members that an app uses on `Nimvello.notify` are unchanged: the observable state is still `Rx`, and the actions have the same names. It is now typed as the `NotificationService` interface.

| Before | After |
|---|---|
| `NotificationService(repository: ..., ...)` | `NimvelloNotify(repository: ..., ...)` |
| `extends NotificationService` | `extends NimvelloNotify`, or `implements NotificationService` for one of your own |
| `Get.find<NimvelloNotify>()` | `NimvelloNotifications.notify` |
| `Nimvello.notify.repository`, `pushAdapter`, `localAdapter`, `auth`, `feature`, `permission`, `nav`, `config`, `onNotificationTap` | Keep your own reference to what you passed to `NimvelloNotificationsPlugin`, or use the facade (`Nimvello.auth`, `Nimvello.feature`, ...) |

`NimvelloNotificationsPlugin(service:)` replaces the service. Tests can pass a `FakeNotificationService`, see [Testing notifications](../notifications.md#testing).

## Notification failures

Failures of notifications were only printed. See [Failures](../notifications.md#failures).

| Before | After |
|---|---|
| `await Nimvello.notify.fetch()` completes when the load fails | It throws a `NimvelloFailure`. Call `NimvelloNotifications.notify.fetch()` in `run()`, or catch it. The same goes for `markAsRead`, `markAllAsRead` and `registerDeviceToken` |
| `requestPermission`, `showLocal`, `scheduleLocal`, `cancelLocal` and `cancelAllLocal` throw the plugin's error | They throw a `NimvelloFailure` with it as the `cause`. An `Error` is thrown as it is |
| `disposeForUser` of a `NimvelloNotify` throws when the server or the adapter fails | It completes; the failure is in `lastFailure` |
| `implements NotificationService` | Add `Rxn<NotificationFailure> get lastFailure` |
| An answer of the notifications endpoint that is not a list, or holds something else than objects, loads an empty or shorter list | It is a failure. Answer a list, or an object with it under `data` or `notifications` |
| `NotificationsPage` from `nimvello make:notifications` | It keeps working, but a failed load or mark is then an unhandled error: run `nimvello make:notifications --force`, or catch it in your page |

## Local notifications

`LocalNotificationAdapter` is the one local notification contract. `NimvelloNativeNotifications`, `FlutterLocalNotificationsNativeAdapter`, `FakeNativeNotifications`, `NativeNotificationsCompat` and their models are removed.

| Before | After |
|---|---|
| `FlutterLocalNotificationsNativeAdapter()` | `plugins: [LocalNotificationsAdapter()]`, used through `NimvelloNotifications.notify` |
| `initialize()` | `boot()` and the login call `init()`, also with nobody signed in, when `NotificationConfig.enabled` is true. It never prompts: ask with `requestPermission()` |
| `show(NimvelloNativeNotification(...))` | `NimvelloNotifications.notify.showLocal(id:, title:, body:, payload:, actions:, silent:)`. `body` is required; pass `''` for none |
| `NimvelloNativeAction` | `LocalNotificationAction` |
| `NimvelloNotificationActivation` | `LocalNotificationActivation` |
| `activations.listen`, `actionId != null` | `NimvelloNotifications.notify.localActions.listen` |
| `activations.listen`, `actionId == null` | `onTap` of `NimvelloNotificationsPlugin`; `notification.data` is the payload (or its `data` map, when it has one) with the id as `local_notification_id` and any platform data as `local_notification_data` |
| `cancel`, `cancelAll` | `cancelLocal`, `cancelAllLocal` |
| `dispose()` | Delete it |
| `FakeNativeNotifications` | `FakeNotificationService`, or `FakeLocalNotificationAdapter` ([Test doubles](#test-doubles)) |
| `NativeNotificationsCompat(native)` | `LocalNotificationsAdapter()` |

Adapters and fakes of your own:

- `show` takes `id`, `actions` and `silent`.
- `LocalNotificationTapSource.onTap` is replaced by `LocalNotificationActivationSource.activations`.
- `NotificationService` has `initLocal()` and `localActions`, and `showLocal` takes `id`, `actions` and `silent`. `FakeNotificationService.shown` holds `LocalNotificationRecord`s, not titles.

Who receives a tap or a press now depends on the user who showed the notification: see [Which user gets it](../packages/local-notifications.md#which-user-gets-it).

The payload key `veloraId` is gone; the id is now under `nimvello_id`. Notifications that an earlier version showed or scheduled keep working when tapped. Two limits for them:

- An action press is delivered only while nobody is signed in, because the notification names no user.
- A button of a Windows toast shown by an earlier version reports its action id, but not the notification's id or payload.

## Test doubles

Fakes are exported only by the `testing.dart` library of their package. Add the import to the tests that use them.

| Before | After | Import |
|---|---|---|
| `FakeWindowPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeDesktopStoragePort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeSessionMarkerPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeSessionEndPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeTrayPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeAutoStartPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeSingleInstancePort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeStartupPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeLinkPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakePowerPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeHotkeyPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeForegroundAppPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeClipboardPastePort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeTextInjectionPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeSecureFieldGuardPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `FakeOverlayHudPort` | unchanged | `package:nimvello_desktop/testing.dart`, no longer `nimvello_desktop.dart` |
| `InMemoryNotificationRepository` | `FakeNotificationRepository` | `package:nimvello/testing.dart`, no longer `nimvello.dart` |
| `InMemoryLocalNotificationAdapter` in a test | `FakeLocalNotificationAdapter` | `package:nimvello_notifications/testing.dart` or `package:nimvello/testing.dart` |
| `InMemoryLocalNotificationAdapter` in app code, to show nothing | `const NoopLocalNotificationAdapter()` | `package:nimvello_notifications/nimvello_notifications.dart` or `package:nimvello/nimvello.dart` |

`NimvelloNotificationsPlugin` without a local notification adapter uses `NoopLocalNotificationAdapter`. It records nothing, so a test that reads `shown` or `scheduled` passes `localAdapter: FakeLocalNotificationAdapter()` to the plugin. It also accepts a payload that cannot be stored as JSON, which the old default rejected; a device adapter and the fake reject it.

## Typed failures

`NimvelloFailure` and `Result<T>` are in `nimvello_core`; see [Failures and results](../packages/core.md#failures-and-results). Nothing that an app calls throws or returns something else than before.

| Before | After |
|---|---|
| `implements ApiException` | Add `toFailure` and `isTimeout` |
| A class of your own named `Result`, `Success`, `Failed`, `FailureSource` or like a failure case, such as `NetworkFailure` | Your own declaration wins over the import. Where two imports clash, add `hide` to one of them or use a prefix |

## Controller failures

| Before | After |
|---|---|
| `T? value = await run(task)` | `switch (await run(task)) { case Success(:final value): ... case Failed(:final failure): ... }` |
| `await run(task); if (error.value.isNotEmpty) return;` | `if (await run(task) case Failed()) return;` |
| `controller.error` (`RxString`) | `controller.failure`, or `controller.errorMessage` for the text; read either in an `Obx` |
| `ever(error, ...)` | Act on the `Result` of the run |
| `error.value = e.toString()` | Do the work inside `run()` |
| `clearError()` | `clearFailure()` |
| `run(rethrowError: true)` | Read `Failed.failure`; its `cause` is what was thrown |
| `errorFormatter: (Object error) => String` | `errorFormatter: (NimvelloFailure failure) => String?`, `null` for the default text |

The text on screen no longer holds the exception, nor the server's `message`. To keep the server's words for a refusal:

```dart
errorFormatter: (failure) => switch (failure) {
  ValidationFailure(cause: ApiException(:final message)) => message,
  _ => null,
},
```

Translate the other texts with the keys under `failure.` in `lang/<locale>.json`. The field messages of a 422 still show under the fields of a `NimvelloFormController`, when the status is below 500. `ApiException.message` can hold the text of Dio, so show `error.toFailure().message` where you showed it.

Pages generated earlier call the old members: change them as above. A new `make:module` returns `Result<T>` from the controller and no longer adds `common.record_not_found` to `lang/`.

`make:module <name> --form` on a small module made earlier keeps its controller, and stops without writing anything until `show`, `create` and `updateRecord` return `Future<Result<...>>`, as the new form page needs.

## Auth session storage

| Before | Now |
|---|---|
| The token in `storage.getToken()`, the user in the preference `velora.auth.user` | One record under `nimvello.auth.session` and a secret per session revision under `nimvello.auth.secret.<id>.<revision>.<random>`. Moved at the first start; see [What is stored](../auth.md#what-is-stored) |
| `storage.getToken()` to read the session's token | `Nimvello.auth.token()`; `AuthService.storedSecret(storage)` without a booted app |
| Your own client with `readToken: storage.getToken`, or a `NimvelloApiService` without `readToken` | `session: () => Nimvello.auth.requestSession()`, see [Request sessions](#request-sessions). The old slot stays empty |
| `AuthService(tokenStore: store)` and `auth.tokenStore` | `AuthService(secretStore: store)`. `store` implements `SessionSecretStore`; when it is a `TokenStore` too, its token is moved. Without that, users sign in again |
| `actingAs(user)` sent the token that was in the storage | Pass it: `Nimvello.actingAs(user, token: 'test-token')` |
| A stored user whose session the driver refused was dropped | Their id stays as the owner of the data: `storedData` is not `null`, and the logout hooks run before somebody else signs in |
| `hasStoredUser` and `storedUserId` read the storage | `storedData`: `null` without stored data, else its `userId`, which is `null` when unknown. Known once `init()` has run |
| `storage.clear()` removed the stored user | On Linux and Windows the record is a file of its own and stays. Call `logout()` to end a session |

Rolling an app back to an earlier version signs the user out there: it finds nothing of the session. If somebody else signs in there and the app is updated again, it starts signed out, and the logout hooks run before anybody signs in.

Tests that seeded `velora.auth.user` and `setToken` still work, as the data is moved. Assertions on those keys read nothing anymore.

## Auth sessions

| Before | Now |
|---|---|
| `login`, `signIn` or `answer` while somebody is signed in replaced the session | They throw `AlreadySignedInException` and the driver is not called. `await logout()` first. A logout that fails because secure storage refuses to delete has still signed out |
| `logout()` cleared at once although a session write was under way | It waits for the write |
| `me()` without a session could sign in the user that the driver loaded | It returns `null` |
| Code that ran a logout of its own set `auth.state` | A `LogoutHandler` only calls `remoteLogout` and `clearSession`; the service sets `state` |
| `actingAs` wrote `currentUser` and `state` | It opens a session. Tests that set `currentUser.value` themselves don't, so `session` stays `SignedOut`; use `Nimvello.actingAs` |

Treat `currentUser` and `state` as read only: `session` does not follow a value that you set.

`Session`, `SignedIn`, `SignedOut`, `Ending`, `SignInAttempt`, `NoAttempt`, `Attempting`, `Challenged` and `SessionHandle` are new exports. Where one clashes with a name of your own, add `hide` to the import.

## Logout cleanup results

| Before | Now |
|---|---|
| `class Cache extends GetxService with LogoutAwareDefaults` | Add `@override String get id => 'cache';`. Keep the id in later versions |
| `LogoutHook(onBeforeLogout: ...)` | `LogoutHook(id: 'drafts', onBeforeLogout: ...)` |
| `context.onBeforeLogout(hook)` | `context.onBeforeLogout(name, hook)` |
| Registering two participants that do the same | Give each its own id: a taken id throws an `ArgumentError` |
| `lifecycle.beforeLogout()` and the other phases | `final run = lifecycle.cleanup(); await run.beforeLogout(); ...; run.finish()` |
| `Future<void> logout()` | `Future<CleanupResult> logout()`. `await logout()` still compiles; a subclass or fake that overrides it returns a result |
| A hook that failed did not stop the next user's sign-in | It throws `CleanupPendingException` until the hook returns, see [When a cleanup does not finish](../auth.md#when-a-cleanup-does-not-finish) |
| `AuthService(onUserReplaced: ...)` | Attach a `LogoutHandler`; its `clean` runs instead |
| `LogoutHandler.run(remoteLogout:, clearSession:)` | It also gets `pending` and `onRecovered`, returns a `CleanupResult`, and `clean` is new. `clearSession` no longer throws: `logout()` does, afterwards |

A hook must be safe to run twice.

`CleanupResult`, `Clean`, `Pending` and `LogoutCleanup` are new exports. Where one clashes with a name of your own, add `hide` to the import.

## Replaced sessions and shared stores

| Before | Now |
|---|---|
| A class of your own that implements `LogoutHandler` | Implement `leave`: leave the user's pages and forget what is in memory, without logout hooks, see [A replaced session](../auth.md#a-replaced-session) |
| A class of your own that implements `NimvelloStorage` | Implement `fetchString`: the stored string now, also from another isolate, without changing what `get` answers |
| A class of your own that implements `NotificationService` | Implement `forgetUser`: clear the user's state in memory and keep the device token |
| A `SessionRecordStore` of your own that answers from a cache | `read` answers what is stored now |
| `SharedPreferences.setPrefix('x.')` | Also pass `StorageService(preferencesPrefix: 'x.')` to `boot(storage:)` |
| `await auth.logout()` in a logout hook gave the result of the run | It is answered at once with `Pending`; the caller of the run gets its result |

## Request sessions

| Before | Now |
|---|---|
| `ApiHttpClient(readToken: read)` | `ApiHttpClient(session: () => session)`, where `session` implements `RequestSession`; see [Session](../packages/http.md#session) |
| `NimvelloApiService(config: c, storage: s)` | `NimvelloApiService(config: c, session: () => Nimvello.auth.requestSession())` |
| `api.onUnauthorized = ...` | `RequestSession.reject`. A `FakeApiClient` has no such member either |
| A class of your own that implements `ApiClient` | Remove `onUnauthorized` |
| A request made before a logout and sent after it went out without a token | It fails with `sessionEnded` |
| The token was read from storage for each request | It is kept in memory. A token written to storage from outside is not seen; an interceptor that refreshes hands it to the driver's `AuthSink.update` |
| A token that another isolate stored was sent at once | One request fails with a 401, and the next one carries it |
| A locked keyring failed the requests of the session | They are sent with the token in memory |
| A late 401 of an earlier session had `sessionEnded` false | It is `true` |

## Retries

`RetryInterceptor` repeats reads only.

| Before | Now |
|---|---|
| A write with an `Idempotency-Key` header was retried | It fails at the first error. Send a write that has to arrive through the [outbox](../packages/offline.md), or repeat it in your code |
| `extra[RetryInterceptor.retryKey]`, `RetryInterceptor(retryNonIdempotent: true)` | Removed, as above |
| `extra[RetryInterceptor.autoKeyExtra]` | Removed: no header allows a retry |
| `TRACE` was retried | It is not |
| A request with a `FormData` body could be sent again | It is not retried |

## Offline outbox

The queue of `nimvello_offline`, one value in storage, is replaced by a table in the app's database, see [nimvello_offline](../packages/offline.md).

| Before | Now |
|---|---|
| `nimvello_offline` alone | It needs `nimvello_db`: add it and `NimvelloDbPlugin()`, or run `nimvello install nimvello_offline` again. On the web, `nimvello_db` needs [`sqlite3.wasm` and `drift_worker.dart.js`](../packages/db.md#cross-platform) |
| A plain `api.post` made offline was queued and sent later | It throws an `ApiException` with `isConnectionError`, which `run()` turns into a `NetworkFailure`, or a `TimeoutFailure` on a timeout. Use `NimvelloOffline.outbox.commit(local: ..., op: OutboxOp.post(...))` or an `OfflineFirstRepository` |
| `NimvelloOffline.queue`, `OfflineRequestQueue` | `NimvelloOffline.outbox`, `Outbox` |
| `queue.pending`, a list of `OfflineRequest` | `await outbox.entries()`, or `outbox.watch()`, of `OutboxEntry`: `request.path` is `entry.op.path` |
| `NimvelloOfflinePlugin(onRejected: ...)` | A refused write stays as `OutboxState.failed`. Watch it, see [Tell the user](../packages/offline.md#tell-the-user-about-a-refused-write). An offline module made earlier has no such listener; add one, and let the user retry or discard instead of discarding in the listener |
| A refused write was dropped | It is kept until `retry` or `discard`, holds back later writes of its record, and `pull()` leaves the record alone |
| `excludedPaths`, `shouldQueue`, `unscopedPathsToQueue`, `OfflineQueueInterceptor` | Removed: only what you put into the outbox is sent later |
| `replayTimeout`, `maxTimeoutRetries` | `Outbox(receiveTimeout:)`; a timeout is retried like a lost connection |
| `OfflineFirstRepository(queue: ...)` | `OfflineFirstRepository(outbox: ...)` |
| A write was stored apart from the local change | Both happen in one transaction. `commit` throws `OutboxClosedException` while the session ends, and a `StateError` for a signed-in user without an id |
| The writes of a session that the server rejected stayed | They are deleted, as after `logout()`. Only an expired session keeps them |

At the first start, the writes of the earlier queue move into the outbox and keep their `Idempotency-Key`. A write without a recorded user goes to the user whose data is on the device, else it is a guest's. It is dropped when there is data on the device whose user is unknown. Rolling an app back to an earlier version doesn't bring them back.

## Theme mode

`Nimvello.theme` replaces the theme mode code of an app, see [theme mode](../architecture.md#theme-mode).

| Before | Now |
|---|---|
| Your own `Rx<ThemeMode>` with `Nimvello.storage`, as in the earlier recipe | `Nimvello.theme.mode` and `Nimvello.theme.setMode(mode)` |
| The mode stored under `themeMode` or a key of your own | `nimvello.theme.mode`. To keep the users' choice, once after boot: `final old = Nimvello.storage.get<String>('themeMode');` then `await Nimvello.theme.setMode(ThemeMode.values.byName(old)); await Nimvello.storage.remove('themeMode');` when `old` is not `null` |

## App updates

`nimvello_app_updates` now depends on `nimvello_core` and `get`, and is registered by `boot`, see [nimvello_app_updates](../packages/app-updates.md).

| Before | Now |
|---|---|
| `NimvelloAppUpdates.official(...)`, kept by the app | `NimvelloAppUpdatesPlugin(...)` in `boot`, then `NimvelloAppUpdates.updates` |
| `official(...)` in a background isolate | `StoreAppUpdates.official(...)` |
| `NimvelloAppUpdates(adapter: ...)` | `StoreAppUpdates(adapter: ...)`, given to the plugin as `updates:` |
| The type `NimvelloAppUpdates` in your classes and in `showNimvelloUpdateDialog` | `AppUpdates` |
| `check()` answering `UpdateStatus.failed` with `error` | `check()` throws `AppUpdateException` with the `cause` |
| `UpdateCheck` with an `error` field | Remove `error:` where you build one |
| `update`, `download`, `install` and `openStore` answering `UpdateAction.failed` | They throw `AppUpdateException`, as does `showNimvelloUpdateDialog`. A download that fails after it started still shows as `UpdatePhase.failed` |
| A custom `StoreUpdateAdapter` returning `failed` | It throws |

## Realtime

`nimvello_realtime` now depends on `nimvello_core` and `get`, so it needs Flutter, see [nimvello_realtime](../packages/realtime.md).

| Before | Now |
|---|---|
| `RealtimeConnection(endpoint: ...)` | `NimvelloRealtimePlugin()` in `boot`, then `NimvelloRealtime.realtime.connection(endpoint: ...)` |
| `RealtimeConnection(...)` in a background isolate | `const WebSocketRealtime().connection(...)` |
| `send` throwing `StateError` or `FormatException` | It throws `RealtimeException`, with `connection` or `protocol` |
| `RealtimePoller.onError` receiving a `StateError` for a cursor that did not advance | A `RealtimeException` with `protocol` |
