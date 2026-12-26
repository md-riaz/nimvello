import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/material.dart';
import 'package:nimvello/nimvello.dart';

void main() {
  const request = ConfirmationRequest(
    title: 'Delete',
    message: 'Continue?',
    confirmLabel: 'Yes',
    cancelLabel: 'No',
    destructive: true,
  );
  const presenter = MaterialFeedbackPresenter();

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> pumpApp(WidgetTester tester, GlobalKey<NavigatorState> key) =>
      tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Scaffold()));

  testWidgets('success and error show as snack bars', (tester) async {
    await pumpApp(tester, Get.key);

    presenter.success('Saved');
    presenter.error('Try again');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);

    ScaffoldMessenger.of(Get.key.currentContext!).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('confirm answers with the button, and no on dismissal', (
    tester,
  ) async {
    await pumpApp(tester, Get.key);

    Future<bool> ask(Future<void> Function() answer) async {
      final result = presenter.confirm(request);
      await tester.pumpAndSettle();
      expect(find.text('Continue?'), findsOneWidget);
      await answer();
      await tester.pumpAndSettle();
      return result;
    }

    expect(await ask(() => tester.tap(find.text('Yes'))), isTrue);
    expect(await ask(() => tester.tap(find.text('No'))), isFalse);
    expect(await ask(() => tester.tapAt(const Offset(5, 5))), isFalse);
  });

  testWidgets('uses the navigator key it was given', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await pumpApp(tester, key);

    MaterialFeedbackPresenter(navigatorKey: key).success('Saved');
    await tester.pumpAndSettle();

    expect(find.text('Saved'), findsOneWidget);
  });

  test('without a navigator, messages drop and confirm throws', () {
    presenter.success('Saved');
    presenter.error('Failed');
    expect(presenter.confirm(request), throwsStateError);
  });
}
