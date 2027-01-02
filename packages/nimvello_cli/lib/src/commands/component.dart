import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

import '../shared/args.dart';
import '../shared/output.dart';

void runComponent(CliArgs args) {
  args.parse(flags: {'source'}, options: {'detail'});
  final detail = args.option('detail') ?? 'full';
  if (detail != 'brief' && detail != 'full') {
    invalidArgument('--detail must be brief or full.');
  }
  final project = NimvelloProject.find(Directory.current.path);
  final catalog = NimvelloUiCatalog.load(project);
  final version = catalog.package.version ?? 'unknown version';

  if (args.positional.isEmpty) {
    if (args.json) {
      printJson(
        nimvelloEnvelope('component.list', {
          'components': [for (final c in catalog.components) catalog.brief(c)],
        }, project),
      );
      return;
    }
    stdout.writeln('nimvello_flutter_ui $version');
    String? category;
    for (final c in catalog.components) {
      if (c.category != category) {
        category = c.category;
        stdout.writeln('\n$category');
      }
      stdout.writeln('  ${c.name}');
    }
    return;
  }

  final component = catalog.find(args.positional.first);
  if (args.flag('source') && !args.json) {
    stdout.writeln(catalog.sourcePath(component));
    return;
  }
  final data = catalog.detail(component, full: detail == 'full');
  if (args.json) {
    printJson(
      nimvelloEnvelope('component.detail', {
        ...data,
        if (args.flag('source')) 'sourcePath': catalog.sourcePath(component),
      }, project),
    );
    return;
  }

  final d = catalog.declaration(component);
  final out = StringBuffer()
    ..writeln('${component.name} (${d.kind}) — nimvello_flutter_ui $version')
    ..writeln(NimvelloUiCatalog.importLine)
    ..writeln('Category: ${component.category}')
    ..writeln()
    ..writeln(detail == 'full' ? d.documentation : d.summary);
  if (d.on != null) out.writeln('\nOn: ${d.on}');

  void writeSignature(DartSignature s) {
    final returns = s.returnType == null ? '' : ' → ${s.returnType}';
    out.writeln(
      '\n${s.isConst ? 'const ' : ''}${s.isFactory ? 'factory ' : ''}'
      '${s.name}()$returns',
    );
    for (final parameter in s.parameters) {
      final tags = [
        if (parameter.kind != 'named') parameter.kind,
        if (parameter.isRequired) 'required',
        if (parameter.defaultValue != null) 'default ${parameter.defaultValue}',
      ];
      out.writeln(
        '  ${parameter.name}: ${parameter.type ?? '?'}'
        '${tags.isEmpty ? '' : '  (${tags.join(', ')})'}',
      );
      if (detail == 'full' && parameter.documentation.isNotEmpty) {
        final text = parameter.documentation.replaceAll(RegExp(r'\s+'), ' ');
        out.writeln('      $text');
      }
    }
  }

  d.constructors.forEach(writeSignature);
  if (d.signature != null) writeSignature(d.signature!);
  if (d.staticMethods.isNotEmpty) {
    out.writeln('\nStatic methods:');
    d.staticMethods.forEach(writeSignature);
  }
  if (d.values.isNotEmpty) {
    out.writeln('\nValues:');
    for (final value in d.values) {
      final text = value.documentation.replaceAll(RegExp(r'\s+'), ' ');
      out.writeln(
        detail == 'full' && text.isNotEmpty
            ? '  ${value.name} — $text'
            : '  ${value.name}',
      );
    }
  }
  if (d.members.isNotEmpty) out.writeln('\nMembers: ${d.members.join(', ')}');
  stdout.write(out);
  for (final entry in component.guidance.entries) {
    stdout.writeln('\nGuidance (${entry.key}):');
    for (final note in entry.value) {
      stdout.writeln('  - $note');
    }
  }
}
