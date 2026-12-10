# nimvello_app_updates

`nimvello_app_updates` is an optional Flutter plugin for applications shipped through
Google Play or the Microsoft Store. It works without `Nimvello.boot()`.

## Set up

Add the package from this repository as a Git or path dependency, then construct
one instance for the foreground app. Provide listing identifiers for the native
Store links and their web fallbacks. Availability comes from the installed app's
identity in the store.

```dart
import 'package:nimvello_app_updates/nimvello_app_updates.dart';

final updates = NimvelloAppUpdates.official(
  androidPackageName: 'com.example.app',
  microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
  shouldDefer: () => busy(),
);
```

## Check and install

Call `check()` after the app starts, on resume, or from a settings action. Concurrent
checks on the same instance share one request. Use the result's status to
distinguish an available update, an active download, a download ready to
install, an up-to-date install, an unsupported install, and a failed check.
Android reports Play's available version code when present. The Microsoft Store
check uses package applicability and may leave the version empty.

For an available or downloaded update, use `showNimvelloUpdateDialog` with your
localized copy, or render your own prompt and call `update(offer)`. The defer
callback is read before showing the built-in prompt and again when the user acts.
If the app is busy, call `check()` and offer the update again once it is ready.
Applications with a custom prompt should also check `updates.isDeferred` just
before displaying it.

An Android flexible update returns `downloadStarted` when the user accepts the
download. Listen to `downloadReady` while the app is open and check again on
resume. Offer installation separately because completing the update restarts
the app. On Windows, the Store handles download and installation for an
eligible Store-signed MSIX package. The Store may close the app to finish
installation, so request it only when the app can be interrupted.

`openStore()` remains available when the check or in-app installation fails.
It tries the store client and then the HTTPS listing if the client cannot
open. An update cancellation can be handled as a normal user choice.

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
    final updates = NimvelloAppUpdates.official(androidPackageName: 'com.example.app');
    final offer = await updates.check();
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
  final NimvelloAppUpdates updates;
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

Wrap the Windows app page in this owner (pass the app's call-state `ValueListenable<bool>`). It starts checks after the first frame, prompts only while the app is resumed, retries when a call ends or the app resumes, and cancels the timer/listener when removed:

```dart
class WindowsUpdateCheckOwner extends StatefulWidget {
  const WindowsUpdateCheckOwner({required this.callActive, required this.child, super.key});
  final ValueListenable<bool> callActive;
  final Widget child;

  @override
  State<WindowsUpdateCheckOwner> createState() => _WindowsUpdateCheckOwnerState();
}

class _WindowsUpdateCheckOwnerState extends State<WindowsUpdateCheckOwner> with WidgetsBindingObserver {
  late final NimvelloAppUpdates updates;
  late final DailyWindowsUpdateChecks checks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    updates = NimvelloAppUpdates.official(
      microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
      shouldDefer: () => widget.callActive.value,
    );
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

Use a Play Internal App Sharing build and a newer version code to exercise the
Android flow. On Windows, use an older Microsoft Store-installed MSIX with a
newer package available to the test account. Unpackaged Windows builds and
developer-signed MSIX packages report an unsupported check and can still open
the configured listing.
