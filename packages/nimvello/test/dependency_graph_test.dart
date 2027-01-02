import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Notifications are a plugin: an app without it carries no notification
/// package.
void main() {
  test('nimvello depends on no notification package, directly or not', () {
    final seen = <String>{};
    final pending = [Directory.current];
    while (pending.isNotEmpty) {
      final package = pending.removeLast();
      final lines = File('${package.path}/pubspec.yaml').readAsLinesSync();
      var inDependencies = false;
      for (final line in lines) {
        if (line.startsWith(RegExp(r'[^\s#]'))) {
          inDependencies = line.startsWith('dependencies:');
          continue;
        }
        if (!inDependencies) continue;
        final name = RegExp(r'^  (\w+):').firstMatch(line)?.group(1);
        if (name == null || !seen.add(name)) continue;
        final sibling = Directory('${package.parent.path}/$name');
        if (sibling.existsSync()) pending.add(sibling);
      }
    }

    expect(seen, contains('nimvello_auth'));
    expect(
      seen.where((name) => name.contains(RegExp('notification|fcm'))),
      isEmpty,
    );
  });
}
