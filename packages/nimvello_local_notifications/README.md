# nimvello_local_notifications

On-device local notifications for Nimvello apps: a `LocalNotificationAdapter` over `flutter_local_notifications`.

Wired by hand as `Nimvello.boot(localAdapter: NimvelloLocalNotificationsAdapter())`. `nimvello install nimvello_local_notifications` adds the dependency and prints the steps.

Requires Flutter >=3.47.0 / Dart >=3.13.0. Not published to pub.dev yet; use a git or path dependency.

Full guide: [`docs/packages/local-notifications.md`](../../docs/packages/local-notifications.md).

Android foreground service starts can be wrapped with
`AndroidForegroundServiceGuard`, which returns started, background-start
blocked, or failed results. `NimvelloAndroidOngoingNotification` supplies quiet
notification defaults (`onlyAlertOnce`), optional dismissal repost handling,
and an explicit exit action identifier. See
[`docs/notifications.md`](../../docs/notifications.md#android-foreground-services)
for Android 12/14/15 behavior and the phone-call manifest requirements.
