import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/app_shell.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';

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
  if (File(path).existsSync() && !args.flag('force')) {
    fail('$path already exists. Use --force to overwrite it.');
  }
  final font = args.option('font');
  final fontArgument = font == null
      ? ''
      : 'textTheme: ThemeData(fontFamily: ${jsonEncode(font).replaceAll(r'$', r'\$')}).textTheme';
  writeFile(path, generatePresetTheme(preset, fontArgument));
  stdout.writeln('Created $path');
}
