import 'dart:io';

import 'package:nimvello_storage/nimvello_storage.dart';

import 'session_stores.dart';

/// The record in a file of its own, replaced by renaming a complete temporary
/// file over it. For Linux and Windows, where `shared_preferences` rewrites its
/// file in place.
class FileSessionRecordStore implements SessionRecordStore {
  const FileSessionRecordStore(this.directory);

  static const fileName = 'nimvello_session.json';

  final Future<Directory> Function() directory;

  @override
  Future<String?> read() => _guard(() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  });

  @override
  Future<void> write(String record) => _guard(() async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // Two processes of the app must not write into one temporary file.
    final temporary = File('${file.path}.$pid.tmp');
    await temporary.writeAsString(record, flush: true);
    await temporary.rename(file.path);
  });

  Future<File> _file() async =>
      File('${(await directory()).path}${Platform.pathSeparator}$fileName');

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        StorageException(PreferenceSessionRecordStore.key, error),
        stackTrace,
      );
    }
  }
}
