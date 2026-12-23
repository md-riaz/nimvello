import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:expense_book/app/modules/dashboard/pages/dashboard_page.dart';
import 'package:expense_book/main.dart';

void main() {
  setUp(() async {
    await Nimvello.testBoot(locales: ['en']);
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
  });
  tearDown(() async => Nimvello.reset());
  testWidgets('app starts', (tester) async {
    await tester.pumpWidget(const ExpenseBookApp());
    await tester.pumpAndSettle();
    expect(find.byType(DashboardPage), findsOneWidget);
  });
}
