import 'dart:convert';

import 'package:path/path.dart' as p;

import '../generators/app_shell.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/project_plan.dart';

void runMakeTheme(List<String> arguments) {
  final args = CliArgs(arguments)
    ..parse(flags: {'force'}, options: {'preset', 'font'}, maxPositional: 0);
  final preset = args.option('preset') ?? 'aurora';
  if (!{'aurora', 'meadow', 'neutral', 'corporate'}.contains(preset)) {
    invalidArgument(
      'Unknown preset: $preset. Use aurora, meadow, neutral, or corporate.',
    );
  }
  final path = p.join('lib', 'resources', 'theme', 'app_theme.dart');
  final font = args.option('font');
  final fontArgument = font == null
      ? ''
      : 'textTheme: ThemeData(fontFamily: ${jsonEncode(font).replaceAll(r'$', r'\$')}).textTheme';
  final theme = generatePresetTheme(preset, fontArgument);
  final plan = ProjectPlan();
  if (args.flag('force')) {
    plan.write(path, theme);
  } else {
    plan.create(
      path,
      theme,
      taken: () => fail('$path already exists. Use --force to overwrite it.'),
    );
  }
  plan
    ..say('Created $path')
    ..apply();
}
