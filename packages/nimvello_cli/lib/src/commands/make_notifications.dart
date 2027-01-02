import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import '../shared/args.dart';
import '../shared/files.dart';
import '../shared/notification_docs.dart';
import 'install.dart';

void runMakeNotifications(List<String> args) {
  final parsed = CliArgs(args)..parse(flags: {'force'}, maxPositional: 0);
  final force = parsed.flag('force');
  requirePackage('nimvello_notifications');

  final base = p.join('lib', 'app', 'modules', 'notifications');
  writeKept(
    p.join(base, 'pages', 'notifications_page.dart'),
    generateNotificationsPage(),
    force: force,
  );
  writeKept(
    p.join(base, 'widgets', 'notification_badge.dart'),
    generateNotificationBadge(),
    force: force,
  );
  writeNotificationsAi(force: force);
  writePushReminderDocs(includeFcm: true, includeLocal: true, force: force);
  stdout.writeln('Created notifications module.');
  stdout.writeln(
    'Add a route for NotificationsPage.route that builds '
    'const NotificationsPage() to your app router.',
  );
}
