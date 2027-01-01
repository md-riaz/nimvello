/// The `NimvelloDbPlugin` that `nimvello install nimvello_db` puts in
/// `Nimvello.boot()`.
const emptyDbPlugin =
    'NimvelloDbPlugin(location: DbLocation.applicationSupport)';

const _imports = '// nimvello:migration-imports';
const _migrations = '    // nimvello:migrations';
const _clearOnLogout = '    // nimvello:clear-on-logout';

/// `lib/database/schema.dart` before its first migration.
const emptySchema =
    '''import 'package:nimvello_db/nimvello_db.dart';

$_imports

/// The app's database. `nimvello make:migration` and
/// `nimvello make:module --offline` add to it.
final appSchema = DbSchema.fromMigrations(
  location: DbLocation.applicationSupport,
  migrations: [
$_migrations
  ],
  // Emptied when the user signs out.
  clearOnLogout: [
$_clearOnLogout
  ],
);
''';

/// Makes [main] open the database of `lib/database/schema.dart`. Returns `null`
/// when it doesn't open the empty one that `nimvello install` wired.
String? useAppSchema(String main) {
  if (emptyDbPlugin.allMatches(main).length != 1) return null;
  final import = RegExp(
    r"^import '(?!package:|dart:)",
    multiLine: true,
  ).firstMatch(main);
  if (import == null) return null;
  final newline = main.contains('\r\n') ? '\r\n' : '\n';
  return main
      .replaceFirst(emptyDbPlugin, 'NimvelloDbPlugin.fromSchema(appSchema)')
      .replaceRange(
        import.start,
        import.start,
        "import 'database/schema.dart';$newline",
      );
}

/// Adds the migration [className] in `migrations/[file]` to [schema], the
/// source of `lib/database/schema.dart`, and [table] to the tables that a
/// logout empties. Returns `null` when a marker comment is missing.
String? addMigrationToSchema(
  String schema, {
  required String file,
  required String className,
  String? table,
}) {
  final lines = {
    _imports: "import 'migrations/$file';",
    _migrations: '    $className(),',
    if (table != null) _clearOnLogout: "    '$table',",
  };
  if (lines.keys.any((marker) => marker.allMatches(schema).length != 1)) {
    return null;
  }
  final newline = schema.contains('\r\n') ? '\r\n' : '\n';
  var result = schema;
  for (final MapEntry(key: marker, value: line) in lines.entries) {
    result = result.replaceFirst(marker, '$line$newline$marker');
  }
  return result;
}

/// The version of the next migration, given the sources of the present ones.
/// Starts at 2: version 1 is the empty database that `nimvello install` opens.
int nextMigrationVersion(Iterable<String> migrations) {
  var highest = 1;
  for (final source in migrations) {
    for (final match in RegExp(
      r'int\s+get\s+version\s*=>\s*(\d+)',
    ).allMatches(source)) {
      final version = int.parse(match.group(1)!);
      if (version > highest) highest = version;
    }
  }
  return highest + 1;
}

/// Has the plain `NimvelloOfflinePlugin()` in [main] tell the user when the
/// server refuses a change that was made offline.
String reportRejectedWrites(String main) => main.replaceFirst(
  'NimvelloOfflinePlugin()',
  'NimvelloOfflinePlugin(onRejected: (request, error) => '
      'Nimvello.feedback.error(error.toFailure().message))',
);

/// Words that SQLite doesn't take as the name of a table.
const sqlKeywords = {
  'add', 'all', 'alter', 'and', 'as', 'between', 'case', 'check', 'commit', //
  'constraint', 'create', 'default', 'delete', 'distinct', 'drop', 'else',
  'exists', 'foreign', 'from', 'group', 'having', 'in', 'index', 'insert',
  'into', 'is', 'join', 'limit', 'not', 'null', 'on', 'or', 'order', 'primary',
  'references', 'returning', 'select', 'set', 'table', 'then', 'to',
  'transaction', 'union', 'unique', 'update', 'using', 'values', 'when',
  'where',
};
