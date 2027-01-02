import 'dart:convert';
import 'dart:io';

import 'project_plan.dart';

/// Plans a file of a module, unless the app already has a different one there.
/// A file with exactly [replaceExact] is one that nobody changed, and is
/// replaced. Returns whether the file will have [content].
bool writeModuleFile(
  ProjectPlan plan,
  String path,
  String content, {
  String? replaceExact,
}) {
  final type = plan.typeOf(path);
  if (type == FileSystemEntityType.notFound) {
    plan.write(path, content);
    return true;
  }
  if (type == FileSystemEntityType.file) {
    if (plan.read(path).replaceAll('\r\n', '\n') == content) {
      return true;
    }
    if (replaceExact != null) {
      final expected = utf8.encode(replaceExact);
      final actual = plan.readBytes(path);
      if (actual.length == expected.length &&
          expected.indexed.every((entry) => actual[entry.$1] == entry.$2)) {
        plan
          ..write(path, content)
          ..say('Updated $path.');
        return true;
      }
    }
  }
  plan.say('Kept existing $path.');
  return false;
}

/// Plans [content] at [path], unless the app already has a different file
/// there and [force] is false.
void writeKept(
  ProjectPlan plan,
  String path,
  String content, {
  required bool force,
}) {
  if (force) {
    plan.write(path, content);
  } else {
    writeModuleFile(plan, path, content);
  }
}
