import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import '../../expenses/expenses_repository.dart';

class DashboardController extends NimvelloController {
  final ExpensesRepository expenses;

  DashboardController(this.expenses);

  final total = Rx<num>(0);

  /// How many changes wait for the server.
  final waiting = 0.obs;

  @override
  void onInit() {
    super.onInit();
    listenStream(
      expenses.watchAll(),
      (rows) => total.value = rows.fold<num>(0, (sum, row) => sum + row.amount),
    );
    listenStream(NimvelloOffline.outbox.watch(), _onOutbox);
    run(expenses.pull, reportError: false);
  }

  /// Tells the user about a change that the server refused, and gives up on it,
  /// so that the next pull brings the server's version back.
  void _onOutbox(List<OutboxEntry> entries) {
    waiting.value = entries
        .where((entry) => entry.state == OutboxState.pending)
        .length;
    for (final entry in entries) {
      if (entry.failure case final failure? when _told.add(entry.id)) {
        Nimvello.feedback.error(failure.message);
        NimvelloOffline.outbox.discard(entry.id);
      }
    }
  }

  final _told = <String>{};

  Future<void> switchLanguage() =>
      Nimvello.setLocale(Nimvello.locale?.languageCode == 'bn' ? 'en' : 'bn');
}
