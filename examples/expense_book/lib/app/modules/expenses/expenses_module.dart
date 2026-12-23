import 'expenses_controller.dart';
import 'expenses_repository.dart';

class ExpensesModule {
  const ExpensesModule._();

  static ExpensesController controller() =>
      ExpensesController(ExpensesRepository());
}

class ExpensesRoutes {
  static const index = '/expenses';
  static String show(String id) => '$index/$id';
  static const create = '$index/create';
  static String edit(String id) => '$index/$id/edit';
}
