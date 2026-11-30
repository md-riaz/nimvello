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

On Android, create an updater in your Workmanager callback and call `check()`.
The Android check uses the application context, so the callback does not need
an Activity. Register periodic work with a network constraint and use the
result to record availability or send an app-owned notification. Android can
delay periodic work. The foreground app owns update UI and installation.

Windows supports launch, resume, and manual checks, plus an app-owned timer
while the process is running. Microsoft Store manages updates when the app is
closed.

## Verify store distribution

Use a Play Internal App Sharing build and a newer version code to exercise the
Android flow. On Windows, use an older Microsoft Store-installed MSIX with a
newer package available to the test account. Unpackaged Windows builds and
developer-signed MSIX packages report an unsupported check and can still open
the configured listing.
