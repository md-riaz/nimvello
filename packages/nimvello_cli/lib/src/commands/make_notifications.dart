import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import '../shared/args.dart';
import '../shared/files.dart';
import '../shared/notification_docs.dart';
import '../shared/project_plan.dart';
import 'install.dart';

void runMakeNotifications(List<String> args) {
  final parsed = CliArgs(args)..parse(flags: {'force'}, maxPositional: 0);
  final force = parsed.flag('force');
  final plan = ProjectPlan();
  requirePackage(plan, 'nimvello_notifications');

  final base = p.join('lib', 'app', 'modules', 'notifications');
  writeKept(
    plan,
    p.join(base, 'pages', 'notifications_page.dart'),
    generateNotificationsPage(),
    force: force,
  );
  writeKept(
    plan,
    p.join(base, 'widgets', 'notification_badge.dart'),
    generateNotificationBadge(),
    force: force,
  );
  writeNotificationsAi(plan, force: force);
  writePushReminderDocs(
    plan,
    includeFcm: true,
    includeLocal: true,
    force: force,
  );
  plan
    ..say('Created notifications module.')
    ..say(
      'Add a route for NotificationsPage.route that builds '
      'const NotificationsPage() to your app router.',
    )
    ..apply();
}
