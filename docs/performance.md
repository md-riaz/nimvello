# Startup Performance

**What you'll do:** See what Nimvello does before the first frame, keep your own startup work out of the way, and measure the result on a device.

---

## Two stages

`Nimvello.boot()` returns as soon as the first page can be chosen and painted. Call `runApp` right after it.

| Before `runApp` | After the first frame |
|---|---|
| Flutter binding, config, preferences | [`nimvello_notifications`](packages/notifications.md): adapters, listeners, permission prompt, device token, inbox |
| The current and the fallback language | The other languages |
| The stored session (`AuthDriver.restore`) | `AuthDriver.resume` |
| Every plugin's `register` | Every plugin's `afterFirstFrame` |
| Desktop: single instance, window size and position, a hidden start | Desktop: tray, hotkeys, protocol links, auto-start, power events, overlay |
| | `nimvello_offline`: connectivity check and sending the outbox |
| | Your `afterFirstFrame` tasks |

`nimvello_db` opens its database with the first query, not during boot. See [nimvello_db](packages/db.md#boot).

No permission is asked for before the first frame.

## Keep your own startup work out of the way

Everything you await before `runApp` delays the first frame. Give work that the first page doesn't need to `boot`:

```dart
await Nimvello.boot(
  config: config,
  afterFirstFrame: [
    () => remoteSettings.refresh(),
    () => analytics.start(),
  ],
);
runApp(const App());
```

A package of your own uses [`NimvelloPlugin.afterFirstFrame`](plugins.md#work-that-can-wait).

The deferred steps run at the same time, so don't depend on their order. An error is printed and reported to the boot's `BootObserver` as a failed measurement; it never reaches the app.

## Wait for the deferred steps

`Nimvello.ready` completes when they are done, including the user's answer to a permission prompt. Use it in a page that needs one of them:

```dart
await Nimvello.ready;
```

Never await it before `runApp`: the steps wait for the first frame, so it would not complete.

A logout stops a start of notifications that still runs, and a login that comes during it joins it.

Where no widget is ever shown, such as a background isolate, pass `deferStartup: false` and `boot` runs the steps itself. `Nimvello.testBoot()` does that too.

## The launch screen

The system shows a native launch screen until Flutter paints its first frame. `nimvello new` gives the Android, iOS and web launch screens the background of the generated theme, light and dark. When you change the theme, change these too:

| Platform | File |
|---|---|
| Android | `android/app/src/main/res/values*/colors.xml` |
| iOS | `ios/Runner/Assets.xcassets/LaunchBackground.colorset` |
| Web | the `<style>` block in `web/index.html` |

It doesn't change the launch screens of Windows, macOS or Linux. On Windows, `nimvello_desktop` can show a [startup window](packages/desktop.md).

## Measure

Measure a **profile** build on a real device, the slowest one you support. Debug builds are many times slower and say nothing about a release.

```sh
flutter run --profile --trace-startup -d <device>
```

The app closes after its first frame and writes `build/start_up_info.json`. Its `timeToFirstFrameMicros` is the time from the start of the engine to the first frame. The time the system needs to start the process before that is not included; on Android, `adb logcat` prints it as `Displayed <package>/.MainActivity`.

To see where the time goes inside Dart, read the `BootTimer` lines. A generated app prints them in debug and profile builds, ending with `first_frame`; deferred steps follow it. See [Measure startup](packages/core.md#measure-startup) to send them elsewhere.

Launch a few times, force-stopping the app in between, and compare medians.
