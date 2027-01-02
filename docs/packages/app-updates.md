# nimvello_app_updates

`nimvello_app_updates` is an optional Flutter plugin for applications shipped through
Google Play or the Microsoft Store.

## Set up

Run `nimvello install nimvello_app_updates`, which adds the package and passes
`NimvelloAppUpdatesPlugin()` to `Nimvello.boot()`. Give the plugin the listing
identifiers for the native Store links and their web fallbacks. Availability
comes from the installed app's identity in the store.

```dart
import 'package:nimvello_app_updates/nimvello_app_updates.dart';

await Nimvello.boot(
  config: config,
  plugins: [
    NimvelloAppUpdatesPlugin(
      androidPackageName: 'com.example.app',
      microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
      shouldDefer: () => busy(),
    ),
  ],
);

final updates = NimvelloAppUpdates.updates;
```

`NimvelloAppUpdates.updates` returns `AppUpdates`. A class you test takes
`AppUpdates` in its constructor. Where there is no booted app, such as a
background isolate, construct `StoreAppUpdates.official(...)`.

## Check and install

Call `check()` after the app starts, on resume, or from a settings action. Concurrent
checks on the same instance share one request. Use the result's status to
distinguish an available update, an active download, a download ready to
install, an up-to-date install, and an unsupported install.
Android reports Play's available version code when present. The Microsoft Store
check uses package applicability and may leave the version empty.

For an available or downloaded update, use `showNimvelloUpdateDialog` with your
localized copy, or render your own prompt and call `update(offer)`. The defer
callback is read before showing the built-in prompt and again when the user acts.
If the app is busy, call `check()` and offer the update again once it is ready.
Applications with a custom prompt should also check `updates.isDeferred` just
before displaying it.

`update(offer)` does the platform's default flow. On Android it starts a flexible
download, or completes one that is ready. On Windows the Store downloads and
installs in one step for an eligible Store-signed MSIX package, and may close the
app to finish, so call it only when the app can be interrupted.

## Failures

`check`, `update`, `download`, `install` and `openStore` throw an
`AppUpdateException` when the store or the platform cannot do it. It names the
`operation`, keeps the `cause` for logs, and maps to a
[`NimvelloFailure`](core.md#failures-and-results), so `run()` handles it like any
other failure. The dialog throws it too. What is expected is an `UpdateAction`:
`cancelled`, `deferred` and `unsupported` are not failures.

## Download first, install later

Use `download(offer)` and `install(offer)` to show a progress bar and an
"Install now" step on both platforms:

```dart
final offer = await updates.check();
if (offer.status == UpdateStatus.available) {
  await updates.download(offer); // never restarts the app
}

ValueListenableBuilder<UpdateState>(
  valueListenable: updates.state,
  builder: (context, state, child) => switch (state.phase) {
    UpdatePhase.pending => const LinearProgressIndicator(),
    UpdatePhase.downloading => LinearProgressIndicator(value: state.progress),
    UpdatePhase.downloaded => FilledButton(
      onPressed: () => updates.install(offer),
      child: const Text('Install now'),
    ),
    _ => const SizedBox.shrink(),
  },
);
```

| Phase | Meaning |
|---|---|
| `idle` | Nothing is being downloaded or installed. |
| `pending` | The request was made and no bytes have arrived. |
| `downloading` | `progress` is 0 to 1, or null when the Store gives no total. |
| `downloaded` | Ready for `install`. `downloadReady` emits when this phase begins. |
| `installing` | The install was requested. The app can close or restart. |
| `cancelled` | The user or the Store cancelled the download. |
| `failed` | The download or install failed. |

`state` is a `ValueListenable`, so a listener added late gets the current value.
It only tracks `download`, `install` and Play's install states; `update` on
Windows leaves it `idle`.

Both calls honour `shouldDefer`, and return `deferred` while another operation is
running, without sending a second Store request.

`download` returns `downloadStarted` once the Store has accepted the request, or
`cancelled` or `unsupported`. Completion arrives through `state`, and so does a
failure after the call returned. On
Windows the call returns when the first bytes arrive, so keep the UI driven by
`state` while it is waiting. `unsupported` covers both an install that is not from
a store and, on Windows, a Store that no longer lists an update; call `check()` to
tell them apart (`unsupported` or `upToDate`).

`install` accepts the offer that was downloaded, or one whose status is
`readyToInstall`. A cancelled install returns `cancelled`, and a failed one
throws; both leave the phase at `downloaded`, so the user can try again. Call `check()` on
resume to find a download that finished while the app was away. Its answer also
replaces a `pending` or `downloading` phase whose end was missed: `readyToInstall`
makes it `downloaded`, and `available` makes it `idle`. A request that is still
running is not touched. A custom adapter's `check()` must report `downloading`
while a download it started is running.

### Remember a Windows download across restarts

The Store lists a downloaded update as merely available, so supply a place to
save the installed package name. The package keeps no files itself.

```dart
class PreferencesMarkerStore implements UpdateMarkerStore {
  final _prefs = SharedPreferencesAsync();
  static const _key = 'store_update_downloaded_for';

  @override
  Future<String?> read() => _prefs.getString(_key);

  @override
  Future<void> write(String? marker) => marker == null
      ? _prefs.remove(_key)
      : _prefs.setString(_key, marker);
}

NimvelloAppUpdatesPlugin(
  microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
  markerStore: PreferencesMarkerStore(),
)
```

While the same package is still installed and an update is listed, `check()`
reports `readyToInstall`. The marker is removed when the installed package changes
or no update is listed. If the Store has dropped the downloaded files, `install`
downloads them again. Without a `markerStore` the marker lasts only as long as the
instance. Play reports downloaded updates itself and does not use the marker.

A custom `StoreUpdateAdapter`, given to `StoreAppUpdates(adapter: ...)`, with only
`check` and `update` keeps working;
`download` and `install` return `unsupported` for it. Implement
`StagedUpdateAdapter` to support them.

`openStore()` remains available when the check or in-app installation fails.
It tries the store client and then the HTTPS listing if the client cannot
open. An update cancellation can be handled as a normal user choice.

## Test

`FakeAppUpdates` from `package:nimvello_app_updates/testing.dart` asks no store:

```dart
final updates = FakeAppUpdates()..offer = FakeAppUpdates.available;
await Nimvello.testBoot(
  plugins: [NimvelloAppUpdatesPlugin(updates: updates)],
);
```

Set `action` or `failure` to answer something else, and `emit` to move `state`.

## Background checks

These examples keep scheduling, preferences, notifications, and update UI in the app. Add these dependencies to the app (the versions shown were checked against pub.dev):

```yaml
dependencies:
  flutter_local_notifications: ^23.0.4
  shared_preferences: ^2.5.6
  workmanager: ^0.10.10
```

### Android Workmanager

Put the worker in `lib/update_checks.dart` and register it once in `main()`. Keep the callback at the top level so Workmanager can invoke it in a background isolate. The worker initializes its notification plugin in the background isolate before sending a notification. Add `POST_NOTIFICATIONS` to the Android manifest and request permission from foreground UI on Android 13+ before enabling checks; the worker also confirms notifications are enabled and leaves the version unrecorded if they are not. Turning checks off persists the setting and cancels the unique work. The callback only checks and notifies; it does not show UI or install an update.

This recipe uses `SharedPreferencesAsync` for fresh reads and writes in both the foreground and worker. Its default Android backend is DataStore. If your app already keeps these settings in `Nimvello.storage`, use `StorageService.initialize()` in the callback so both sides use the legacy Android preferences file. Await `reload()` before reading settings written by the other isolate, as shown in the [storage background recipe](https://github.com/md-riaz/nimvello/tree/main/packages/nimvello_storage#background-isolates).

```dart
// update_checks.dart
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';
import 'package:workmanager/workmanager.dart';

const _dailyUpdateTask = 'officialStoreDailyUpdateCheck';
const _enabledKey = 'official_update_checks_enabled';
const _notifiedVersionKey = 'official_update_last_notified_version';

@pragma('vm:entry-point')
void updateCheckCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != _dailyUpdateTask) return true;
    final prefs = SharedPreferencesAsync();
    if (!(await prefs.getBool(_enabledKey) ?? false)) return true;
    final notifications = FlutterLocalNotificationsPlugin();
    await notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    if (await notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled() != true) return true;
    final updates = StoreAppUpdates.official(androidPackageName: 'com.example.app');
    final UpdateCheck offer;
    try {
      offer = await updates.check();
    } on AppUpdateException {
      return true; // The next periodic run asks again.
    }
    final version = offer.version;
    if (offer.status != UpdateStatus.available || version == null || version.isEmpty || await prefs.getString(_notifiedVersionKey) == version) return true;
    await notifications.show(
      id: 102,
      title: 'Update available',
      body: 'A new version is available in Google Play.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('official_updates', 'Official app updates', channelDescription: 'Availability of official store updates'),
      ),
    );
    await prefs.setString(_notifiedVersionKey, version);
    return true;
  });
}

Future<void> configureDailyUpdateChecks(bool enabled) async {
  final prefs = SharedPreferencesAsync();
  await prefs.setBool(_enabledKey, enabled);
  if (!enabled) {
    await Workmanager().cancelByUniqueName(_dailyUpdateTask);
    return;
  }
  await Workmanager().registerPeriodicTask(
    _dailyUpdateTask,
    _dailyUpdateTask,
    frequency: const Duration(hours: 24),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
  );
}
```

Initialize the plugins at app startup; adjust notification initialization to your icon/channel configuration:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';
import 'update_checks.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notifications = FlutterLocalNotificationsPlugin();
  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
  await Workmanager().initialize(updateCheckCallbackDispatcher);
  runApp(const MyApp());
}
```

Add this permission under the root `<manifest>` element in `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
```

Request notification permission from a user-facing settings action before enabling checks (after any app-specific explanation), then call `configureDailyUpdateChecks(true)` only if granted:

```dart
Future<bool> requestUpdateNotificationPermission() async =>
    await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission() ?? false;
```

Android treats 24 hours as a minimum interval and may run later under battery or system policy. `ExistingPeriodicWorkPolicy.keep` keeps the already registered periodic job when setup runs again; it is the periodic-work policy type in current Workmanager.

### Windows foreground timer

Windows checks run only while the Flutter process is alive. Put the following in `lib/windows_update_checks.dart`. It persists the setting and availability marker, deduplicates by version if one is supplied, and does not call notification or UI APIs itself.

```dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';

const _enabledKey = 'official_update_checks_enabled';
const _notifiedVersionKey = 'official_update_last_notified_version';
const _windowsAvailabilityKey = 'official_update_windows_available';

Future<void> setWindowsUpdateChecksEnabled(bool enabled) =>
    SharedPreferencesAsync().setBool(_enabledKey, enabled);

class DailyWindowsUpdateChecks {
  DailyWindowsUpdateChecks({required this.updates, required this.onAvailable});
  final AppUpdates updates;
  final Future<bool> Function(UpdateCheck offer) onAvailable;
  Timer? _timer;
  bool _checking = false;
  bool _pendingCheck = false;
  bool _disposed = false;

  Future<void> start() async {
    if (_disposed) return;
    await checkNow();
    if (!_disposed) _timer ??= Timer.periodic(const Duration(hours: 24), (_) => checkNow());
  }

  Future<void> checkNow() async {
    if (_disposed) return;
    if (_checking) {
      _pendingCheck = true;
      return;
    }
    _checking = true;
    try {
      final prefs = SharedPreferencesAsync();
      if (!(await prefs.getBool(_enabledKey) ?? false)) return;
      final offer = await updates.check();
      if (offer.status == UpdateStatus.upToDate) {
        await prefs.remove(_windowsAvailabilityKey);
        return;
      }
      if (offer.status != UpdateStatus.available || updates.isDeferred) return;
      final version = offer.version;
      if (version != null && version.isNotEmpty) {
        if (await prefs.getString(_notifiedVersionKey) == version) return;
      } else {
        if (await prefs.getBool(_windowsAvailabilityKey) ?? false) return;
      }
      // Callback returns false if call-state deferral began before the prompt.
      if (!await onAvailable(offer)) return;
      if (_disposed) return;
      if (version != null && version.isNotEmpty) {
        await prefs.setString(_notifiedVersionKey, version);
      } else {
        await prefs.setBool(_windowsAvailabilityKey, true);
      }
    } on AppUpdateException catch (error) {
      debugPrint('$error'); // The next check asks again.
    } finally {
      _checking = false;
      if (_pendingCheck && !_disposed) {
        _pendingCheck = false;
        unawaited(checkNow());
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
```

Give the plugin the product ID, and let it defer while a call is active. `callActive` is the app's call-state `ValueNotifier<bool>`:

```dart
await Nimvello.boot(
  config: config,
  plugins: [
    NimvelloAppUpdatesPlugin(
      microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
      shouldDefer: () => callActive.value,
    ),
  ],
);
```

Wrap the Windows app page in this owner (pass it the same `callActive`). It starts checks after the first frame, prompts only while the app is resumed, retries when a call ends or the app resumes, and cancels the timer/listener when removed:

```dart
class WindowsUpdateCheckOwner extends StatefulWidget {
  const WindowsUpdateCheckOwner({required this.callActive, required this.child, super.key});
  final ValueListenable<bool> callActive;
  final Widget child;

  @override
  State<WindowsUpdateCheckOwner> createState() => _WindowsUpdateCheckOwnerState();
}

class _WindowsUpdateCheckOwnerState extends State<WindowsUpdateCheckOwner> with WidgetsBindingObserver {
  final AppUpdates updates = NimvelloAppUpdates.updates;
  late final DailyWindowsUpdateChecks checks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    checks = DailyWindowsUpdateChecks(updates: updates, onAvailable: _showOffer);
    widget.callActive.addListener(_onCallStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(checks.start());
    });
  }

  @override
  void didUpdateWidget(WindowsUpdateCheckOwner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.callActive != widget.callActive) {
      oldWidget.callActive.removeListener(_onCallStateChanged);
      widget.callActive.addListener(_onCallStateChanged);
      if (!widget.callActive.value && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(checks.checkNow());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(checks.checkNow());
  }

  void _onCallStateChanged() {
    if (!widget.callActive.value && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(checks.checkNow());
    }
  }

  bool get _canPrompt =>
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      !widget.callActive.value;

  Future<bool> _showOffer(UpdateCheck offer) async {
    if (!_canPrompt || updates.isDeferred) return false;
    final action = await showNimvelloUpdateDialog(
      context,
      updates: updates,
      offer: offer,
      title: 'Update available',
      updateLabel: 'Update',
      laterLabel: 'Later',
      storeLabel: 'Open Store',
    );
    return action != UpdateAction.deferred;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.callActive.removeListener(_onCallStateChanged);
    checks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
```

The callback rechecks `updates.isDeferred` immediately before the prompt; the built-in dialog and `updates.update(offer)` also guard the action. The callback is foreground app code and may use the app's `BuildContext`; the Workmanager callback must not show that dialog. Background callbacks only check and notify or record availability; installation and dialogs remain foreground-only. Persist the Windows setting from the app's settings action with `await setWindowsUpdateChecksEnabled(enabled)`.

The Windows Store check currently reports availability without a version. The native Store API returns applicable updates but no stable available version identifier to this plugin, so exact per-version notification deduplication is not supported on Windows. This example uses a persisted versionless fallback: it records the first available result and suppresses further notices until a successful `upToDate` check clears the marker. This can miss a later update if the Store remains in `available` state continuously, while per-version deduplication can notify once for each distinct available version. The fallback avoids repeating the same availability notice, but does not meet exact version deduplication. Do not substitute the installed version or a timestamp; neither identifies the available update.

## Verify store distribution

Unpackaged Windows builds and developer-signed MSIX packages report an
unsupported check and can still open the configured listing. Automated tests
cannot reach a real Store or Play download, so check these by hand before a
release that changes the update flow.

### Microsoft Store

1. Install the app from the Store on a test account (a package flight works), then
   publish a submission with a higher version to the same flight.
2. Call `check()`: it reports `available`.
3. Call `download(offer)` and accept the Store dialog. The progress rises to the
   end, the phase becomes `downloaded`, and the app stays open.
4. Restart the app and call `check()`: with a `markerStore` it reports
   `readyToInstall`.
5. Call `install(offer)`, accept the dialog, and confirm the new version runs.
   Then `check()` reports `upToDate`.
6. Repeat step 3 and refuse the dialog: the result is `cancelled`.
7. Quit the app during a download: it exits without a crash.

### Google Play

1. Upload a build to Play Internal App Sharing and install it, then upload one
   with a higher version code and open its link.
2. Call `check()`, then `download(offer)` and accept the dialog. The progress
   rises and the phase becomes `downloaded`.
3. Restart the app and call `check()`: it reports `readyToInstall`.
4. Call `install(offer)` and confirm the app restarts on the new version.
5. Repeat step 2 and cancel: the result is `cancelled`.
