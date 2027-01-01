import 'package:nimvello/nimvello.dart';

import 'expenses_model.dart';
import 'expenses_repository.dart';

class ExpensesController extends NimvelloFormController {
  final ExpensesRepository repository;

  ExpensesController(this.repository);

  /// The records on this device, again after every change.
  Stream<List<ExpensesModel>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<Result<void>> pull() => run(repository.pull);

  Future<Result<ExpensesModel>> show(String id) {
    return run(() => repository.show(id));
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
