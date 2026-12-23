import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:expense_book/app/modules/auth/pages/login_page.dart';
import 'package:expense_book/main.dart';

import '../../boot.dart';

void main() {
  setUp(() async => bootForTest());
  tearDown(() async => Nimvello.reset());

  // The first page may still be loading, so this doesn't wait for a spinner.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a guest starts on the login page', (tester) async {
    await tester.pumpWidget(const ExpenseBookApp());
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('logging out returns to the login page', (tester) async {
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
    await tester.pumpWidget(const ExpenseBookApp());
    await settle(tester);
    expect(find.byType(LoginPage), findsNothing);

    unawaited(Nimvello.logout());
    await settle(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(Nimvello.auth.check, isFalse);
  });
}
