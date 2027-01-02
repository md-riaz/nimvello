import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

YamlMap? parseModulePubspec(String source) {
  try {
    final doc = loadYaml(source);
    return doc is YamlMap ? doc : null;
  } on YamlException {
    return null;
  }
}

String siblingConstraint(String pubspec, String name, String fallback) {
  final doc = loadYaml(pubspec);
  if (doc is! Map || doc['dependencies'] is! Map) return fallback;
  final source = doc['dependencies']['nimvello'];
  if (source is! Map) return fallback;
  final path = source['path'];
  if (path is String) {
    return yamlBlock({
      'path': p.posix.join(p.posix.dirname(path.replaceAll('\\', '/')), name),
    });
  }
  final git = source['git'];
  if (git is String) {
    return yamlBlock({
      'git': {'url': git, 'path': name},
    });
  }
  if (git is Map && git['url'] is String) {
    final originalPath = git['path'];
    return yamlBlock({
      if (git['ref'] == null && source['version'] != null)
        'version': source['version'],
      'git': {
        'url': git['url'],
        'ref': ?git['ref'],
        'tag_pattern': ?git['tag_pattern'],
        'path': originalPath is String
            ? p.posix.join(p.posix.dirname(originalPath), name)
            : name,
      },
    });
  }
  return fallback;
}

/// [map] as the YAML that follows a dependency's name in a pubspec.
String yamlBlock(Map<String, Object?> map, [int indent = 4]) => [
  for (final MapEntry(:key, :value) in map.entries)
    if (value is Map<String, Object?>)
      '\n${' ' * indent}$key:${yamlBlock(value, indent + 2)}'
    else
      '\n${' ' * indent}$key: ${yamlText('$value')}',
].join();

/// Quotes [text] unless it is a plain URL, path or name.
String yamlText(String text) =>
    RegExp(r'^(?!(true|false|null)$)[a-zA-Z.][\w./:@-]*[\w/]$').hasMatch(text)
    ? text
    : jsonEncode(text);
