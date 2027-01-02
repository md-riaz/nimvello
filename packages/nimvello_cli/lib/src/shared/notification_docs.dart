import 'package:path/path.dart' as p;

import '../generators/notifications.dart';
import 'files.dart';

void writeNotificationsAi({required bool force}) {
  writeKept(p.join('.ai', 'notifications.md'), notificationsAi, force: force);
}

void writePushReminderDocs({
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
    writeKept(p.join('docs', 'reminders', '$key.md'), value, force: force);
  }
}
