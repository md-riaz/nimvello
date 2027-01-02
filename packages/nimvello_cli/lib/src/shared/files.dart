import 'dart:convert';
import 'dart:io';

bool writeModuleFile(String path, String content, {String? replaceExact}) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    writeFile(path, content);
    return true;
  }
  if (type == FileSystemEntityType.file) {
    final file = File(path);
    if (file.readAsStringSync().replaceAll('\r\n', '\n') == content) {
      return true;
    }
    if (replaceExact != null) {
      final expected = utf8.encode(replaceExact);
      final actual = file.readAsBytesSync();
      if (actual.length == expected.length &&
          expected.indexed.every((entry) => actual[entry.$1] == entry.$2)) {
        file.writeAsStringSync(content);
        stdout.writeln('Updated $path.');
        return true;
      }
    }
  }
  stdout.writeln('Kept existing $path.');
  return false;
}

String readIfExists(File file) =>
    file.existsSync() ? file.readAsStringSync() : '';

/// Writes [content] to [path], unless the app already has a different file
/// there and [force] is false.
void writeKept(String path, String content, {required bool force}) {
  if (force) {
    writeFile(path, content);
  } else {
    writeModuleFile(path, content);
  }
}

void writeFile(String path, String content) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}
