import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '../../expenses/expenses_repository.dart';

class DashboardController extends NimvelloController {
  final ExpensesRepository expenses;

  DashboardController(this.expenses);

  final total = Rx<num>(0);

  int get waiting => NimvelloOffline.queue.pending.length;

  @override
  void onInit() {
    super.onInit();
    listenStream(
      expenses.watchAll(),
      (rows) => total.value = rows.fold<num>(0, (sum, row) => sum + row.amount),
    );
    run(expenses.pull, reportError: false);
  }

  Future<void> switchLanguage() =>
      Nimvello.setLocale(Nimvello.locale?.languageCode == 'bn' ? 'en' : 'bn');
}
