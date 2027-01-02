import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/args.dart';

void runMakeAgents(List<String> arguments) {
  final args = CliArgs(arguments)..parse(flags: {'dry-run'}, maxPositional: 0);
  final file = File(p.join(Directory.current.path, 'AGENTS.md'));
  final existing = file.existsSync() ? file.readAsStringSync() : '';
  final updated = upsertNimvelloAgentsSection(existing);
  if (updated == existing) {
    stdout.writeln('AGENTS.md is already up to date.');
    return;
  }
  final dryRun = args.flag('dry-run');
  if (!dryRun) file.writeAsStringSync(updated);
  stdout.writeln(
    existing.isEmpty
        ? '${dryRun ? 'Would create' : 'Created'} AGENTS.md with the Nimvello section.'
        : '${dryRun ? 'Would update' : 'Updated'} the Nimvello section in AGENTS.md.',
  );
}
