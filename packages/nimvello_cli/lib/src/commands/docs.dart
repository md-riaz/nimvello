import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';
import '../shared/output.dart';

void runDocs(CliArgs args) {
  args.parse();
  final project = NimvelloProject.find(Directory.current.path);
  if (args.positional.isEmpty) {
    if (args.json) {
      printJson(
        nimvelloEnvelope('docs.list', {
          'topics': [for (final t in nimvelloDocsTopics) t.toJson()],
        }, project),
      );
      return;
    }
    final width = nimvelloDocsTopics
        .map((t) => t.id.length)
        .reduce((a, b) => a > b ? a : b);
    for (final topic in nimvelloDocsTopics) {
      stdout.writeln('${topic.id.padRight(width)}  ${topic.title}');
    }
    return;
  }

  final id = args.positional.first;
  final topic = nimvelloDocsTopics.where((t) => t.id == id).firstOrNull;
  if (topic == null) {
    throw NimvelloCliError(
      NimvelloErrorCode.unknownDocsTopic,
      'No docs topic named $id',
      suggestions: suggestNames(id, nimvelloDocsTopics.map((t) => t.id)),
    );
  }
  if (project == null) {
    throw const NimvelloCliError(
      NimvelloErrorCode.projectRequired,
      'Run this inside a Flutter project so the page matches its installed '
      'Nimvello packages.',
    );
  }

  final file = project.docsFile(topic.path);
  final online = Uri.parse(nimvelloDocsSiteUrl)
      .resolve(
        '${topic.path.substring('docs/'.length, topic.path.length - 3)}/',
      )
      .toString();
  final content = file == null ? null : File(file).readAsStringSync();
  if (args.json) {
    printJson(
      nimvelloEnvelope('docs.page', {
        ...topic.toJson(),
        'installed': content != null,
        'file': file,
        'content': content,
        'online': online,
      }, project),
    );
    return;
  }
  if (content != null) {
    stdout.write(content);
  } else {
    stdout.writeln(
      '${topic.title}: this page is not part of the installed packages.\n'
      'Online (latest version, may differ from what is installed): $online',
    );
  }
}
