import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:expense_book/app/modules/expenses/expenses_module.dart';

import '../../boot.dart';

void main() {
  setUp(bootForTest);
  tearDown(Nimvello.reset);

  test(
    'a record made offline is in the list and waits for the server',
    () async {
      final controller = ExpensesModule.controller();

      await controller.create({'name': 'Tea', 'amount': 30});

      expect((await controller.watch().first).single.name, 'Tea');
      final waiting = await NimvelloOffline.outbox.entries();
      expect(waiting.single.op.path, '/expenses');
      controller.onClose();
    },
  );
}
