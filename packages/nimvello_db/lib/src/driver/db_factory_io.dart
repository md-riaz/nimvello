import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../location.dart';

/// Native default executor: a `NativeDatabase` (via `package:sqlite3`,
/// dlopen-ing the platform's SQLite) running in a background isolate via
/// [NativeDatabase.createInBackground].
///
/// The file path comes from [resolveNimvelloDbPath]. Wrapped in a
/// [LazyDatabase] so that directory lookup (async and platform-channel-backed)
/// only happens once the database is first used, not at construction time.
QueryExecutor defaultNimvelloDbExecutor(
  String databaseName, {
  DbLocation location = DbLocation.documents,
  DbDirectoryResolver? directoryResolver,
}) {
  return LazyDatabase(() async {
    final path = await resolveNimvelloDbPath(
      databaseName,
      location: location,
      directoryResolver: directoryResolver,
    );
    return NativeDatabase.createInBackground(File(path));
  });
}

/// Resolves [databaseName] to a file path.
///
/// An absolute name is returned unchanged. A relative name is joined to the
/// directory of [location], and missing parent directories are created so a
/// name such as `data/app.db` works.
Future<String> resolveNimvelloDbPath(
  String databaseName, {
  DbLocation location = DbLocation.documents,
  DbDirectoryResolver? directoryResolver,
}) async {
  if (p.isAbsolute(databaseName)) return databaseName;
  final directory = await (directoryResolver ?? _platformDirectory)(location);
  final path = p.join(directory, databaseName);
  await Directory(p.dirname(path)).create(recursive: true);
  return path;
}

Future<String> _platformDirectory(DbLocation location) async {
  final directory = switch (location) {
    DbLocation.applicationSupport => await getApplicationSupportDirectory(),
    DbLocation.documents => await getApplicationDocumentsDirectory(),
  };
  return directory.path;
}

/// In-memory native executor backed by [NativeDatabase.memory], primarily for
/// unit tests.
QueryExecutor inMemoryNimvelloDbExecutor() => NativeDatabase.memory();
