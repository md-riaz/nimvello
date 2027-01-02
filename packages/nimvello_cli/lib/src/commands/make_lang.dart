import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/project_plan.dart';
import '../shared/translator.dart';

void runMakeLang(List<String> arguments) {
  final args = CliArgs(arguments)..parse();
  final locale = args.positional.firstOrNull ?? '';
  if (!RegExp(r'^[a-z]{2,3}(_[A-Z]{2})?$').hasMatch(locale)) {
    fail('Give a language such as bn or pt_BR.');
  }
  final source = File(p.join('lang', 'en.json'));
  if (!source.existsSync()) {
    fail(
      'There is no lang/en.json here. Set up an existing app as '
      'docs/localization.md says, then run this again.',
    );
  }
  final target = p.join('lang', '$locale.json');
  readLanguageFile(source);
  final plan = ProjectPlan();
  if (File(target).existsSync()) {
    readLanguageFile(File(target));
    plan.say('Kept existing $target.');
  } else {
    plan
      ..copy(source.path, target)
      ..say('Created $target. Translate its texts.');
  }

  final mainPath = p.join('lib', 'main.dart');
  final main = plan.readIfExists(mainPath);
  final updated = addLocaleToConfig(main, locale);
  if (updated == null) {
    plan.say(
      "Add '$locale' to `locales` in the NimvelloConfig of your app, for "
      "example `locales: ['en', '$locale'],`.",
    );
  } else if (updated != main) {
    plan
      ..write(mainPath, updated)
      ..say("Added '$locale' to `locales` in $mainPath.");
  }
  plan.apply();
}
