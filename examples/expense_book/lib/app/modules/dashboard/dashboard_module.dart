import '../expenses/expenses_repository.dart';
import 'controllers/dashboard_controller.dart';

class DashboardModule {
  const DashboardModule._();

  static DashboardController controller() =>
      DashboardController(ExpensesRepository());
}
