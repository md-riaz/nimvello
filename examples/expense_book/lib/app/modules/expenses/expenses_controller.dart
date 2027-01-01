import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'expenses_model.dart';
import 'expenses_repository.dart';

class ExpensesController extends NimvelloFormController {
  final ExpensesRepository repository;

  ExpensesController(this.repository);

  /// The records on this device, again after every change.
  Stream<List<ExpensesModel>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<Result<void>> pull() => run(repository.pull);

  /// The refused change of each record that has one, by the record's id.
  Stream<Map<String, OutboxEntry>> watchRefused() => repository.watchRefused();

  /// Says that the server refused a change, once for each. The change stays
  /// until the user retries or discards it.
  void reportRefused() {
    listenStream(watchRefused(), (refused) {
      for (final entry in refused.values) {
        if (!repository.outbox.markReported(entry.id)) continue;
        Nimvello.feedback.error(entry.failure!.message);
      }
    });
  }

  Future<Result<void>> retry(OutboxEntry entry) {
    return run(() => repository.outbox.retry(entry.id));
  }

  /// Gives up on the refused change of a record, and on those made after it.
  Future<Result<void>> discard(String id) => run(() => repository.discard(id));

  Future<Result<ExpensesModel>> show(String id) {
    return run(() => repository.show(id), reportError: false);
  }

  Future<Result<ExpensesModel>> create(Map<String, dynamic> data) {
    return run(
      () => repository.store(data),
      successMessage: 'expenses.created'.trans(),
    );
  }

  Future<Result<ExpensesModel>> updateRecord(
    String id,
    Map<String, dynamic> data,
  ) {
    return run(
      () => repository.update(id, data),
      successMessage: 'expenses.updated'.trans(),
    );
  }

  Future<Result<void>> destroy(String id) {
    return run(
      () => repository.destroy(id),
      successMessage: 'expenses.deleted'.trans(),
    );
  }
}
