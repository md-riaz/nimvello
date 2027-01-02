import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import 'files.dart';
import 'project_plan.dart';

void writeNotificationsAi(ProjectPlan plan, {required bool force}) {
  final path = p.join('.ai', 'notifications.md');
  writeKept(plan, path, notificationsAi, force: force);
}

void writePushReminderDocs(
  ProjectPlan plan, {
  required bool includeFcm,
  required bool includeLocal,
  required bool force,
}) {
  for (final MapEntry(:key, :value) in {
    'android': generateAndroidReminder(includeFcm: includeFcm),
    'ios': generateIosReminder(includeFcm: includeFcm),
    'web': generateWebReminder(includeFcm: includeFcm),
    'laravel': generateLaravelReminder(
      includeFcm: includeFcm,
      includeLocal: includeLocal,
    ),
  }.entries) {
    writeKept(
      plan,
      p.join('docs', 'reminders', '$key.md'),
      value,
      force: force,
    );
  }
}
