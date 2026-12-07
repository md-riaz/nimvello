import 'package:nimvello_core/nimvello_core.dart';

import 'nimvello_table.dart';

/// Adapts a [NimvelloTable] to the [NimvelloRepository] contract, so a local
/// sqflite-backed table is a drop-in repository alongside remote-backed
/// implementations.
class NimvelloDbRepository<T, ID> implements NimvelloRepository<T, ID> {
  final NimvelloTable<T, ID> table;

  NimvelloDbRepository(this.table);

  @override
  Future<List<T>> index() => table.all();

  @override
  Future<T> show(ID id) async {
    final model = await table.find(id);
    if (model == null) {
      throw StateError('No row found in "${table.table}" for id $id.');
    }
    return model;
  }

  @override
  Future<T> store(Map<String, dynamic> data) => table.create(data);

  @override
  Future<T> update(ID id, Map<String, dynamic> data) async {
    await table.update(id, data);
    return show(id);
  }

  @override
  Future<void> destroy(ID id) async {
    await table.delete(id);
  }
}
