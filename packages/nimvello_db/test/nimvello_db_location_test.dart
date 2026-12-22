import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_db/src/driver/db_factory_io.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late List<DbLocation> requested;

  Future<String> resolver(DbLocation location) async {
    requested.add(location);
    return p.join(root.path, location.name);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('nimvello_db_location');
    requested = [];
  });

  tearDown(() => root.delete(recursive: true));

  group('resolveNimvelloDbPath', () {
    test('uses an absolute path as given, without a lookup', () async {
      final absolute = p.join(root.path, 'chosen', 'app.db');

      for (final location in DbLocation.values) {
        final path = await resolveNimvelloDbPath(
          absolute,
          location: location,
          directoryResolver: resolver,
        );
        expect(path, absolute);
      }

      expect(requested, isEmpty);
      expect(Directory(p.dirname(absolute)).existsSync(), isFalse);
    });

    test('joins a relative name to the directory of its location', () async {
      for (final location in DbLocation.values) {
        final path = await resolveNimvelloDbPath(
          'app.db',
          location: location,
          directoryResolver: resolver,
        );
        expect(path, p.join(root.path, location.name, 'app.db'));
      }

      expect(requested, DbLocation.values);
    });

    test('creates the parent directories of a nested name', () async {
      final path = await resolveNimvelloDbPath(
        p.join('data', 'app.db'),
        location: DbLocation.applicationSupport,
        directoryResolver: resolver,
      );

      expect(Directory(p.dirname(path)).existsSync(), isTrue);
    });
  });

  test('existing callers keep opening the documents database', () {
    expect(NimvelloDbPlugin().location, DbLocation.documents);
    expect(const DbSchema().location, DbLocation.documents);
    expect(
      DbSchema.fromMigrations(migrations: []).location,
      DbLocation.documents,
    );
  });

  test('fromSchema passes the schema location to the plugin', () {
    final plugin = NimvelloDbPlugin.fromSchema(
      DbSchema.fromMigrations(
        migrations: [],
        location: DbLocation.applicationSupport,
      ),
      directoryResolver: resolver,
    );

    expect(plugin.location, DbLocation.applicationSupport);
    expect(plugin.directoryResolver, isNotNull);
  });

  test('AppDatabase opens its file in the resolved directory', () async {
    final database = await AppDatabase(
      databaseName: 'app.db',
      version: 1,
      migrations: const [],
      location: DbLocation.applicationSupport,
      directoryResolver: resolver,
    ).open();
    addTearDown(database.close);
    await database.db.customStatement('CREATE TABLE notes (id INTEGER)');

    expect(requested, [DbLocation.applicationSupport]);
    expect(
      File(p.join(root.path, 'applicationSupport', 'app.db')).existsSync(),
      isTrue,
    );
    expect(Directory(p.join(root.path, 'documents')).existsSync(), isFalse);
  });
}
