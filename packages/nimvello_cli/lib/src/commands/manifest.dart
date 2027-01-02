import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';
import '../shared/output.dart';

void runManifest(CliArgs args) {
  args.parse(maxPositional: 0);
  final project = NimvelloProject.find(Directory.current.path);
  NimvelloUiCatalog? catalog;
  try {
    catalog = NimvelloUiCatalog.load(project);
  } on NimvelloCliError {
    // Outside a project, or without nimvello_flutter_ui: the component count is null.
  }
  final manifest = nimvelloManifest(catalog: catalog);
  if (args.json) {
    printJson(nimvelloEnvelope('manifest', manifest, project));
    return;
  }
  stdout
    ..writeln(
      '$nimvelloCliName $nimvelloCliVersion (JSON apiVersion '
      '$nimvelloApiVersion)',
    )
    ..writeln('Commands: ${nimvelloCommands.map((c) => c.name).join(', ')}')
    ..writeln(
      'JSON output: '
      '${nimvelloCommands.where((c) => c.json).map((c) => c.name).join(', ')}',
    )
    ..writeln('Packages: ${nimvelloPackageCatalog.keys.join(', ')}')
    ..writeln('Docs topics: ${nimvelloDocsTopics.map((t) => t.id).join(', ')}')
    ..writeln(
      catalog == null
          ? 'Components: unknown (no project with nimvello_flutter_ui here)'
          : 'Components: ${catalog.components.length} in nimvello_flutter_ui '
                '${catalog.package.version ?? ''}',
    )
    ..writeln(
      'Error codes: ${NimvelloErrorCode.all.map((e) => e.code).join(', ')}',
    );
}
