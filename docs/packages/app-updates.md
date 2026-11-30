# velora_app_updates

`velora_app_updates` is an optional Flutter plugin for applications shipped through
Google Play or the Microsoft Store. It works without `Velora.boot()`.

## Set up

Add the package from this repository as a Git or path dependency, then construct
one instance for the foreground app. Provide listing identifiers for the native
Store links and their web fallbacks. Availability comes from the installed app's
identity in the store.

```dart
import 'package:velora_app_updates/velora_app_updates.dart';

final updates = VeloraAppUpdates.official(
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

For an available or downloaded update, use `showVeloraUpdateDialog` with your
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

These examples keep scheduling, preferences, notifications, and update UI in the app. Add the app dependencies `workmanager`, `shared_preferences`, and your chosen notification package. The examples use `flutter_local_notifications` for app-owned notifications.

### Android Workmanager

Register once in `main()` after initializing Flutter. Keep the callback at the top level so Workmanager can invoke it in a background isolate. Persist the enabled flag and last notified version in preferences. Turning checks off cancels the unique work.

```dart
// update_checks.dart
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora_app_updates/velora_app_updates.dart';
import 'package:workmanager/workmanager.dart';

const _dailyUpdateTask = 'officialStoreDailyUpdateCheck';
const _enabledKey = 'official_update_checks_enabled';
const _notifiedVersionKey = 'official_update_last_notified_version';
final _notifications = FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
void updateCheckCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != _dailyUpdateTask) return true;
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_enabledKey) ?? false)) return true;
    final updates = VeloraAppUpdates.official(androidPackageName: 'com.example.app');
    final offer = await updates.check();
    final version = offer.version;
    if (offer.status != VeloraUpdateStatus.available || version == null || version.isEmpty || prefs.getString(_notifiedVersionKey) == version) return true;
    await _notifications.show(102, 'Update available', 'A new version is available in Google Play.', const NotificationDetails(android: AndroidNotificationDetails('official_updates', 'Official app updates', channelDescription: 'Availability of official store updates')));
    await prefs.setString(_notifiedVersionKey, version);
    return true;
  });
}

Future<void> configureDailyUpdateChecks(bool enabled) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_enabledKey, enabled);
  if (!enabled) {
    await Workmanager().cancelByUniqueName(_dailyUpdateTask);
    return;
  }
  await Workmanager().registerPeriodicTask(_dailyUpdateTask, _dailyUpdateTask, frequency: const Duration(hours: 24), constraints: Constraints(networkType: NetworkType.connected), existingWorkPolicy: ExistingWorkPolicy.keep);
}
```

Initialize the plugins at app startup; adjust notification initialization to your icon/channel configuration:

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _notifications.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
  await Workmanager().initialize(updateCheckCallbackDispatcher);
  runApp(const MyApp());
}
```

Android treats 24 hours as a minimum interval and may run later under battery or system policy. Initialize the same notification plugin for background use as required by its package.

### Windows foreground timer

Windows checks run only while the Flutter process is alive. Start the timer from app-owned foreground lifecycle code and cancel it on dispose. The callback below records the version and invokes an app callback; it never displays a dialog itself.

```dart
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora_app_updates/velora_app_updates.dart';

const _enabledKey = 'official_update_checks_enabled';
const _notifiedVersionKey = 'official_update_last_notified_version';

class DailyWindowsUpdateChecks {
  DailyWindowsUpdateChecks({required this.updates, required this.onAvailable});
  final VeloraAppUpdates updates;
  final void Function(VeloraUpdateCheck offer) onAvailable;
  Timer? _timer;

  Future<void> start() async {
    await checkNow();
    _timer ??= Timer.periodic(const Duration(hours: 24), (_) => checkNow());
  }

  Future<void> checkNow() async {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(_enabledKey) ?? false)) return;
    final offer = await updates.check();
    final version = offer.version;
    if (offer.status != VeloraUpdateStatus.available || version == null || version.isEmpty || prefs.getString(_notifiedVersionKey) == version) return;
    await prefs.setString(_notifiedVersionKey, version);
    onAvailable(offer);
  }

  void dispose() => _timer?.cancel();
}
```

Supply an updater with `shouldDefer: () => voipCallActive`. Check `updates.isDeferred` immediately before showing a custom prompt; `showVeloraUpdateDialog` and `updates.update(offer)` also guard the action. Retain the offer while deferred and prompt again after the call ends. Background callbacks only check and notify or record availability; installation and dialogs are foreground-only.

The Windows Store check currently reports availability without a version. The native Store API returns applicable updates but no stable available version identifier to this plugin. Version-based deduplication therefore works when `offer.version` is supplied (currently Android), but cannot be promised on Windows. Do not substitute the installed version or a timestamp; neither identifies the available update. An app-owned cooldown can suppress repeated Windows notices, but does not meet version-based deduplication.

## Verify store distribution

Use a Play Internal App Sharing build and a newer version code to exercise the
Android flow. On Windows, use an older Microsoft Store-installed MSIX with a
newer package available to the test account. Unpackaged Windows builds and
developer-signed MSIX packages report an unsupported check and can still open
the configured listing.
