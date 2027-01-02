import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/notification_docs.dart';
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
  requirePackage('nimvello_notifications');

  writeNotificationsAi(force: force);
  writePushReminderDocs(includeFcm: fcm, includeLocal: local, force: force);
  if (fcm) {
    writeKept(
      p.join('web', 'firebase-messaging-sw.js'),
      generateFirebaseMessagingServiceWorker(),
      force: force,
    );
    stdout.writeln(
      'Set up FCM push. Run `nimvello install nimvello_fcm` for the adapter.',
    );
    return;
  }
  stdout.writeln(
    'Set up local notifications. Run `nimvello install '
    'nimvello_local_notifications` for the adapter.',
  );
}
