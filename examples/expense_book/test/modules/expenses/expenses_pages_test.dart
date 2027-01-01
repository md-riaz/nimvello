import 'dart:async';

import 'package:expense_book/app/modules/expenses/expenses_module.dart';
import 'package:expense_book/app/modules/expenses/pages/expenses_form_page.dart';
import 'package:expense_book/app/modules/expenses/pages/expenses_index_page.dart';
import 'package:expense_book/app/routes/app_routes.dart';
import 'package:expense_book/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

import '../../boot.dart';

void main() {
  late FakeFeedback feedback;

  setUp(() async {
    feedback = FakeFeedback();
    await bootForTest(feedback: feedback);
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
    // The outbox takes the user over in the database. A widget test would wait
    // for ever for work that is still running from here.
    await pumpEventQueue();
  });
  tearDown(() async => Nimvello.reset());

  // The list shows a spinner until the database answers, so this doesn't
  // wait for the app to settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> saveExpense(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(0), 'Tea');
    await tester.enterText(find.byType(TextFormField).at(1), '30');
    await tester.tap(find.byType(FilledButton));
    await settle(tester);
  }

  testWidgets('deleting asks first, and keeps the record when declined', (
    tester,
  ) async {
    final controller = ExpensesModule.controller();
    await controller.create({'name': 'Tea', 'amount': 30});
    await tester.pumpWidget(
      const ExpenseBookApp(initialRoute: ExpensesRoutes.index),
    );
    await settle(tester);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle(tester);
    expect(feedback.confirmations.single.destructive, isTrue);
    expect(find.text('Tea'), findsOneWidget);

    feedback.confirms = true;
    await tester.tap(find.byIcon(Icons.delete_outline));
    await settle(tester);
    expect(find.text('Tea'), findsNothing);
    controller.onClose();
  });

  testWidgets('saving goes back to the page under the form', (tester) async {
    await tester.pumpWidget(const ExpenseBookApp());
    await settle(tester);
    unawaited(Nimvello.nav.to<void>(ExpensesRoutes.create));
    await settle(tester);

    await saveExpense(tester);

    expect(find.byType(ExpensesFormPage), findsNothing);
    expect(Get.currentRoute, AppRoutes.dashboard);
  });

  testWidgets('saving a form that is the only page opens the list', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ExpenseBookApp(initialRoute: ExpensesRoutes.create),
    );
    await settle(tester);

    await saveExpense(tester);

    expect(find.byType(ExpensesIndexPage), findsOneWidget);
    expect(find.byType(ExpensesFormPage), findsNothing);
    expect(Get.key.currentState!.canPop(), isFalse);
  });
}
