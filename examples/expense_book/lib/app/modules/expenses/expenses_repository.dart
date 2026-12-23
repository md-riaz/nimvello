import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:uuid/uuid.dart';

import 'expenses_model.dart';

class ExpensesRepository extends OfflineFirstRepository<ExpensesModel, String> {
  ExpensesRepository()
    : super(
        table: NimvelloDb.table<ExpensesModel, String>(
          table: 'expenses',
          fromMap: ExpensesModel.fromJson,
          toMap: (expense) => expense.toJson(),
        ),
        queue: NimvelloOffline.queue,
        connectivity: NimvelloOffline.connectivity,
        endpoint: '/expenses',
      );

  @override
  Future<ExpensesModel> store(Map<String, dynamic> data) =>
      super.store({...data, 'id': const Uuid().v4()});

  /// Sends the waiting writes, then replaces the local rows by the server's.
  Future<void> pull() async {
    if (!connectivity.isOnline.value) return;
    await queue.flush();
    if (_hasWaitingWrites) return;
    final response = await Nimvello.api.get<List<ExpensesModel>>(
      endpoint,
      parser: (value) => [
        for (final row in value as List)
          ExpensesModel.fromJson(row as Map<String, dynamic>),
      ],
    );
    if (_hasWaitingWrites) return;
    final rows = response.data!;
    final ids = {for (final row in rows) row.id};
    for (final local in await table.all()) {
      if (!ids.contains(local.id)) await table.delete(local.id);
    }
    for (final row in rows) {
      await table.insert(table.toMap(row));
    }
  }

  bool get _hasWaitingWrites =>
      queue.pending.any((request) => request.path.startsWith(endpoint));
}
