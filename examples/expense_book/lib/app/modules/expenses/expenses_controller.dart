import 'package:nimvello/nimvello.dart';

import 'expenses_model.dart';
import 'expenses_repository.dart';

class ExpensesController extends NimvelloFormController {
  final ExpensesRepository repository;

  ExpensesController(this.repository);

  /// The records on this device, again after every change.
  Stream<List<ExpensesModel>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<void> pull() => run(repository.pull);

  Future<ExpensesModel?> show(String id) {
    return run(() => repository.show(id));
  }

  Future<ExpensesModel?> create(Map<String, dynamic> data) {
    return run(
      () => repository.store(data),
      successMessage: 'expenses.created'.trans(),
    );
  }

  Future<ExpensesModel?> updateRecord(String id, Map<String, dynamic> data) {
    return run(
      () => repository.update(id, data),
      successMessage: 'expenses.updated'.trans(),
    );
  }

  Future<bool> destroy(String id) async {
    await run(
      () => repository.destroy(id),
      successMessage: 'expenses.deleted'.trans(),
    );
    return error.value.isEmpty;
  }
}
