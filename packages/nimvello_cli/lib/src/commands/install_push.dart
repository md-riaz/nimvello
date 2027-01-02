import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/notification_docs.dart';
import '../shared/project_plan.dart';
import 'install.dart';

void runInstallPush(List<String> args) {
  final parsed = CliArgs(args)
    ..parse(flags: {'fcm', 'local', 'force'}, maxPositional: 0);
  final fcm = parsed.flag('fcm');
  final local = parsed.flag('local');
  final force = parsed.flag('force');
  if (fcm == local) {
    fail('Use exactly one push installer: install:push --fcm or --local.');
  }
  final plan = ProjectPlan();
  requirePackage(plan, 'nimvello_notifications');

  writeNotificationsAi(plan, force: force);
  writePushReminderDocs(
    plan,
    includeFcm: fcm,
    includeLocal: local,
    force: force,
  );
  if (fcm) {
    writeKept(
      plan,
      p.join('web', 'firebase-messaging-sw.js'),
      generateFirebaseMessagingServiceWorker(),
      force: force,
    );
    plan
      ..say(
        'Set up FCM push. Run `nimvello install nimvello_fcm` for the adapter.',
      )
      ..apply();
    return;
  }
  plan
    ..say(
      'Set up local notifications. Run `nimvello install '
      'nimvello_local_notifications` for the adapter.',
    )
    ..apply();
}
