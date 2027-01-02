import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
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
  if (File(target).existsSync()) {
    readLanguageFile(File(target));
    stdout.writeln('Kept existing $target.');
  } else {
    source.copySync(target);
    stdout.writeln('Created $target. Translate its texts.');
  }

  final mainFile = File(p.join('lib', 'main.dart'));
  final main = readIfExists(mainFile);
  final updated = addLocaleToConfig(main, locale);
  if (updated == null) {
    stdout.writeln(
      "Add '$locale' to `locales` in the NimvelloConfig of your app, for "
      "example `locales: ['en', '$locale'],`.",
    );
  } else if (updated != main) {
    mainFile.writeAsStringSync(updated);
    stdout.writeln("Added '$locale' to `locales` in ${mainFile.path}.");
  }
}
