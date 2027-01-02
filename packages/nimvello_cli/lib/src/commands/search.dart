import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';
import '../shared/output.dart';

void runSearch(CliArgs args) {
  args.parse(options: {'type', 'limit'});
  if (args.positional.isEmpty) invalidArgument('Missing search query.');
  final query = args.positional.first;

  Set<String>? types;
  final type = args.option('type');
  if (type != null) {
    types = type.split(',').map((t) => t.trim()).toSet();
    final unknown = types.difference(nimvelloSearchTypes.toSet());
    if (unknown.isNotEmpty) {
      invalidArgument(
        'Unknown --type ${unknown.join(', ')}. '
        'Use one of: ${nimvelloSearchTypes.join(', ')}.',
      );
    }
  }
  final limit = int.tryParse(args.option('limit') ?? '10');
  if (limit == null || limit < 1) {
    invalidArgument('--limit must be a positive integer.');
  }

  // Components come from the installed nimvello_flutter_ui. Without it the other
  // kinds are still searched, and the output says components were left out.
  final project = NimvelloProject.find(Directory.current.path);
  NimvelloUiCatalog? catalog;
  String? componentsSkipped;
  try {
    catalog = NimvelloUiCatalog.load(project);
  } on NimvelloCliError catch (error) {
    if (error.code == NimvelloErrorCode.invalidRegistry ||
        (types != null && types.length == 1 && types.contains('component'))) {
      rethrow;
    }
    componentsSkipped = error.message;
  }

  final hits = nimvelloSearch(
    query,
    catalog: catalog,
    types: types,
    limit: limit,
  );
  if (args.json) {
    printJson(
      nimvelloEnvelope('search.results', {
        'query': query,
        'componentsSearched': catalog != null,
        'results': [for (final hit in hits) hit.toJson()],
      }, project),
    );
    return;
  }
  if (hits.isEmpty) {
    stdout.writeln('No results for "$query".');
  } else {
    final width = hits
        .map((h) => h.name.length)
        .reduce((a, b) => a > b ? a : b);
    for (final hit in hits) {
      stdout.writeln(
        '${hit.type.padRight(9)}  ${hit.name.padRight(width)}  ${hit.summary}',
      );
    }
  }
  if (componentsSkipped != null &&
      (types == null || types.contains('component'))) {
    stdout.writeln('Components were not searched: $componentsSkipped');
  }
}
