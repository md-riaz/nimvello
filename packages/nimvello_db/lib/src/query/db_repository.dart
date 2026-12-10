import 'package:nimvello_core/nimvello_core.dart';

import 'table.dart';

/// Adapts a [DbTable] to the [Repository] contract, so a local
/// sqflite-backed table is a drop-in repository alongside remote-backed
/// implementations.
class DbRepository<T, ID> implements Repository<T, ID> {
  final DbTable<T, ID> table;

  DbRepository(this.table);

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

typedef NimvelloDbRepository<T, ID> = DbRepository<T, ID>;
