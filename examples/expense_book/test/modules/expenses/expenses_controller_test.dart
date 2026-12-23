import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

import 'package:expense_book/app/modules/expenses/expenses_module.dart';

import '../../boot.dart';

void main() {
  setUp(bootForTest);
  tearDown(Nimvello.reset);

  test('Expenses controller starts idle without an error', () {
    final controller = ExpensesModule.controller();

    expect(controller.loading.value, isFalse);
    expect(controller.error.value, isEmpty);
    controller.onClose();
  });
}
