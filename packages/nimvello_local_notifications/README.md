# nimvello_local_notifications

On-device local notifications for Nimvello apps: a `LocalNotificationAdapter` over `flutter_local_notifications`.

`nimvello install nimvello_local_notifications` adds the dependency and wires `Nimvello.boot(plugins: [LocalNotificationsAdapter()])`. It installs [`nimvello_notifications`](../nimvello_notifications/README.md) first, whose plugin uses the adapter.

Requires Flutter >=3.50.0 / Dart >=3.14.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/local-notifications.md`](../../docs/packages/local-notifications.md).

Android foreground service starts can be wrapped with
`AndroidForegroundServiceGuard`, which returns started, background-start
blocked, or failed results. `AndroidOngoingNotification` supplies quiet
notification defaults (`onlyAlertOnce`), optional dismissal repost handling,
and an explicit exit action identifier. See
[`docs/notifications.md`](../../docs/notifications.md#android-foreground-services)
for Android 12/14/15 behavior and the phone-call manifest requirements.
