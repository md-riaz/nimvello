import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

import '../location.dart';

/// Web default executor: a `WasmDatabase`, resolved via [WasmDatabase.open]
/// which probes the browser for the best available persistence backend
/// (OPFS when available, falling back to IndexedDB) and runs the database in
/// a Web Worker.
///
/// Requires two static assets to be served alongside the app -- see
/// `docs/packages/db.md`'s "Cross-platform" section for exactly where they
/// come from and where to put them:
///
/// - `sqlite3.wasm` (the compiled SQLite WebAssembly module)
/// - `drift_worker.dart.js` (the worker script that hosts the database)
///
/// Wrapped in a [LazyDatabase] so the async probing/worker-spawning only
/// happens once the database is first used, not at construction time.
///
/// [location] and [directoryResolver] only apply to native platforms. The
/// browser decides where the data lives.
QueryExecutor defaultNimvelloDbExecutor(
  String databaseName, {
  DbLocation location = DbLocation.documents,
  DbDirectoryResolver? directoryResolver,
}) {
  return LazyDatabase(() async {
    final result = await WasmDatabase.open(
      databaseName: databaseName,
      sqlite3Uri: Uri.parse('sqlite3.wasm'),
      driftWorkerUri: Uri.parse('drift_worker.dart.js'),
    );
    return result.resolvedExecutor;
  });
}

/// In-memory executor is not supported synchronously on Web because
/// [WasmDatabase] requires loading `sqlite3.wasm` asynchronously.
QueryExecutor inMemoryNimvelloDbExecutor() {
  throw UnsupportedError('AppDatabase.inMemory() is not supported on Web.');
}
