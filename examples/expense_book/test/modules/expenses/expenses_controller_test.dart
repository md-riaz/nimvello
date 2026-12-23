import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:expense_book/app/modules/expenses/expenses_module.dart';
import 'package:expense_book/database/schema.dart';

void main() {
  setUp(
    () => Nimvello.testBoot(
      plugins: [
        NimvelloDbPlugin.inMemory(appSchema),
        NimvelloOfflinePlugin(source: ToggleConnectivitySource(online: false)),
      ],
    ),
  );
  tearDown(Nimvello.reset);

  test(
    'a record made offline is in the list and waits for the server',
    () async {
      final controller = ExpensesModule.controller();

      await controller.create({'name': 'First'});

      expect((await controller.watch().first).single.name, 'First');
      expect(NimvelloOffline.queue.pending.single.path, '/expenses');
      controller.onClose();
    },
  );
}
