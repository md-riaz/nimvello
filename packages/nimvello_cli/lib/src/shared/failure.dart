import 'dart:io';

Never fail(String message) {
  stderr.writeln(message);
  exitCode = 64;
  throw const CliExit();
}

class CliExit implements Exception {
  const CliExit();
}
