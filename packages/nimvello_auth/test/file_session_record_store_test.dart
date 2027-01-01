@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/src/file_session_record_store.dart';

void main() {
  test('writes at the same moment leave one whole record', () async {
    final directory = await Directory.systemTemp.createTemp('nimvello_record');
    addTearDown(() => directory.delete(recursive: true));
    // The isolates of a process share its pid, as these writers do.
    final records = [for (var i = 0; i < 20; i++) '$i' * 10000 * (i % 3 + 1)];

    await Future.wait([
      for (final record in records)
        FileSessionRecordStore(() async => directory).write(record),
    ]);

    expect(
      records,
      contains(await FileSessionRecordStore(() async => directory).read()),
    );
    expect(directory.listSync(), hasLength(1), reason: 'no file is left over');
  });
}
