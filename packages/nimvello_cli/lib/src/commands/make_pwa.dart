import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/pwa.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/naming.dart';
import '../shared/project_plan.dart';

void runMakePwa(List<String> args) {
  final parsed = CliArgs(args)..parse(flags: {'force'}, maxPositional: 0);
  final force = parsed.flag('force');
  final pubspecFile = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }

  final pubspecContent = pubspecFile.readAsStringSync();
  final nameMatch = RegExp(
    r'^name:\s*(.+)$',
    multiLine: true,
  ).firstMatch(pubspecContent);
  final name = nameMatch?.group(1)?.trim();
  if (name == null || name.isEmpty) {
    fail('Could not read the app name from pubspec.yaml.');
  }
  final title = titleCase(name);

  final descriptionMatch = RegExp(
    r'^description:\s*(.+)$',
    multiLine: true,
  ).firstMatch(pubspecContent);
  final rawDescription = descriptionMatch?.group(1)?.trim();
  final description = rawDescription == null || rawDescription.isEmpty
      ? '$title, built with Nimvello.'
      : rawDescription;

  if (!Directory('web').existsSync()) {
    fail(
      'No web/ directory found. Enable web first: '
      '`flutter create --platforms web .`, then re-run `nimvello make:pwa`.',
    );
  }

  final plan = ProjectPlan();
  final manifestPath = p.join('web', 'manifest.json');
  writeKept(
    plan,
    manifestPath,
    generatePwaManifest(title: title, description: description),
    force: force || isFlutterManifest(File(manifestPath), name),
  );
  writeKept(
    plan,
    p.join('web', 'service_worker.js'),
    generateServiceWorker(),
    force: force,
  );

  final indexPath = p.join('web', 'index.html');
  if (!plan.exists(indexPath)) {
    plan.say(
      'web/index.html not found -- add the service worker registration '
      'snippet from docs/pwa.md yourself.',
    );
  } else {
    final indexHtml = plan.read(indexPath);
    if (indexHtml.contains('service_worker.js')) {
      plan.say(
        'web/index.html already registers service_worker.js -- left as-is.',
      );
    } else {
      final bodyClose = indexHtml.lastIndexOf('</body>');
      if (bodyClose == -1) {
        plan.say(
          'web/index.html has no </body> tag -- add the service worker '
          'registration snippet from docs/pwa.md yourself.',
        );
      } else {
        final patched = indexHtml.replaceRange(
          bodyClose,
          bodyClose,
          generateServiceWorkerRegistration(),
        );
        plan.write(indexPath, patched);
        plan.say(
          'Registered web/service_worker.js in web/index.html (caches the app '
          'shell + nimvello_db WASM assets for offline use).',
        );
      }
    }
  }

  plan.say(
    "Place nimvello_db's sqlite3.wasm and drift_worker.dart.js in web/ so the "
    'service worker caches them too -- see docs/packages/db.md.',
  );
  plan.say(
    'Customize the manifest colors/icons and bump CACHE in '
    'service_worker.js when you want to force-refresh a deploy.',
  );
  plan.say(
    'Build and serve over HTTPS to test offline: flutter build web && '
    '(serve build/web). Full guide: docs/pwa.md.',
  );
  plan.apply();
}

/// Whether [file] is the manifest that `flutter create` wrote for the app
/// [name] and nobody changed since, so `make:pwa` may replace it.
bool isFlutterManifest(File file, String name) {
  if (!file.existsSync()) return false;
  try {
    final manifest = jsonDecode(file.readAsStringSync());
    return manifest is Map &&
        manifest['name'] == name &&
        manifest['short_name'] == name &&
        manifest['background_color'] == '#0175C2' &&
        manifest['theme_color'] == '#0175C2' &&
        manifest['description'] == 'A new Flutter project.';
  } on FormatException {
    return false;
  }
}
