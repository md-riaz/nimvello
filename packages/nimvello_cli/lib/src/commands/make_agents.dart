import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/args.dart';
import '../shared/project_plan.dart';

void runMakeAgents(List<String> arguments) {
  final args = CliArgs(arguments)..parse(flags: {'dry-run'}, maxPositional: 0);
  final plan = ProjectPlan();
  final path = p.join(Directory.current.path, 'AGENTS.md');
  final existing = plan.readIfExists(path);
  final updated = upsertNimvelloAgentsSection(existing);
  if (updated == existing) {
    stdout.writeln('AGENTS.md is already up to date.');
    return;
  }
  final dryRun = args.flag('dry-run');
  if (!dryRun) plan.write(path, updated);
  plan.say(
    existing.isEmpty
        ? '${dryRun ? 'Would create' : 'Created'} AGENTS.md with the Nimvello section.'
        : '${dryRun ? 'Would update' : 'Updated'} the Nimvello section in AGENTS.md.',
  );
  plan.apply();
}
