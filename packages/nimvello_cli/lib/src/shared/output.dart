import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';

/// Prints a coded failure: a JSON envelope on stdout under `--json`,
/// otherwise the message and suggestions on stderr. Exits with 64.
void reportError(NimvelloCliError error, {required bool json}) {
  exitCode = 64;
  if (json) {
    printJson(nimvelloErrorEnvelope(error));
    return;
  }
  stderr.writeln(error.message);
  if (error.suggestions.isNotEmpty) {
    stderr.writeln(
      'Did you mean: ${error.suggestions.map((s) => s.name).join(', ')}?',
    );
  }
}

void printJson(Object? value) {
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(value));
}
