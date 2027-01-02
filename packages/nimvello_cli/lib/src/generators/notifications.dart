import 'templates.g.dart';

String generateNotificationsPage() =>
    notificationsNotificationsPageDart.render();

String generateNotificationBadge() =>
    notificationsNotificationBadgeDart.render();

String generateFirebaseMessagingServiceWorker() =>
    notificationsFirebaseMessagingSwJs.render();

final notificationsAi = aiNotificationsMd.render();

String generateAndroidReminder({required bool includeFcm}) =>
    notificationsAndroidMd.render({'includeFcm': '$includeFcm'});

String generateIosReminder({required bool includeFcm}) =>
    notificationsIosMd.render({'includeFcm': '$includeFcm'});

String generateWebReminder({required bool includeFcm}) =>
    notificationsWebMd.render({'includeFcm': '$includeFcm'});

String generateLaravelReminder({
  required bool includeFcm,
  required bool includeLocal,
}) => notificationsLaravelMd.render({
  'includeFcm': '$includeFcm',
  'includeLocal': '$includeLocal',
});
