import 'dart:io';

/// Runs `flutter` in [directory], or returns `null` when it isn't on PATH.
Future<ProcessResult?> runFlutter(List<String> args, String directory) async {
  try {
    return await Process.run(
      'flutter',
      args,
      workingDirectory: directory,
      runInShell: Platform.isWindows,
    );
  } on ProcessException {
    return null;
  }
}

/// What a failed [result] printed: tools differ in which stream they use.
String processError(ProcessResult result) {
  final error = result.stderr.toString().trim();
  return error.isEmpty ? result.stdout.toString().trim() : error;
}
