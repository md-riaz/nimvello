import 'dart:io';

/// Runs `flutter` in [directory], or returns `null` when it isn't on PATH.
ProcessResult? runFlutter(List<String> args, String directory) =>
    runTool('flutter', args, directory);

/// Runs [tool] in [directory], or returns `null` when it isn't on PATH.
ProcessResult? runTool(String tool, List<String> args, String directory) {
  try {
    // `flutter` and `dart` are batch files on Windows, so they need a shell.
    return Process.runSync(
      tool,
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
