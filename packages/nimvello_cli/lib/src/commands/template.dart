import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';
import '../shared/output.dart';
import '../shared/project_plan.dart';

void runTemplate(CliArgs args) {
  args.parse(flags: {'dry-run', 'force'});
  if (args.positional.isEmpty) {
    if (args.json) {
      printJson(
        nimvelloEnvelope('template.list', {
          'templates': [for (final t in nimvelloTemplates) t.toJson()],
        }, null),
      );
    } else {
      for (final t in nimvelloTemplates) {
        stdout.writeln('${t.id}: ${t.description}');
      }
    }
    return;
  }
  final id = args.positional.single;
  final matches = nimvelloTemplates.where((t) => t.id == id);
  if (matches.isEmpty) {
    throw NimvelloCliError(
      NimvelloErrorCode.unknownTemplate,
      'Unknown template: $id',
    );
  }
  final template = matches.single;
  final dryRun = args.flag('dry-run');
  if (!dryRun) {
    final plan = ProjectPlan();
    if (args.flag('force')) {
      plan.write(template.file, template.source);
    } else {
      plan.create(
        template.file,
        template.source,
        taken: () => throw NimvelloCliError(
          NimvelloErrorCode.templateConflict,
          '${template.file} already exists. Use --force to overwrite it.',
        ),
      );
    }
    plan.apply();
  }
  if (args.json) {
    printJson(
      nimvelloEnvelope('template.detail', {
        ...template.toJson(),
        'dryRun': dryRun,
      }, null),
    );
  } else {
    stdout.writeln('${dryRun ? 'Would create' : 'Created'} ${template.file}');
  }
}
