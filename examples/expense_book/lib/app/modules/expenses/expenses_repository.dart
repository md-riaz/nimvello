import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'expenses_model.dart';

/// Reads and writes the records on this device, and sends the writes to the
/// server when there is a connection.
class ExpensesRepository extends OfflineFirstRepository<ExpensesModel, String> {
  ExpensesRepository()
    : super(
        table: NimvelloDb.table(
          table: 'expenses',
          fromMap: ExpensesModel.fromJson,
          toMap: (item) => item.toJson(),
        ),
        endpoint: '/expenses',
      );
}
