import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // The destructor runs while the engine is being destroyed, so unregistering a
  // channel handler from it crashes the app at exit (see AGENTS.md). No handler
  // of this plugin ever has to be unregistered earlier either.
  test('the Windows plugin never unregisters a channel handler', () {
    final sources = Directory('windows')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.cpp'));
    expect(sources, isNotEmpty);
    final unregister = RegExp(
      r'(Set(MethodCall|Stream|Message)Handler|SetUp)\s*\([^;)]*nullptr\s*\)',
    );
    for (final file in sources) {
      expect(
        unregister.hasMatch(file.readAsStringSync()),
        isFalse,
        reason: file.path,
      );
    }
  });

  test('does not depend on a plugin that does', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      isNot(contains('power_state_monitor')),
    );
  });
}
