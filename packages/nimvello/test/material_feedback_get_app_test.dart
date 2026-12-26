import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/material.dart';
import 'package:nimvello/nimvello.dart';

/// `GetMaterialApp` builds the `MaterialApp` of `package:flutter`, so
/// `material_ui` gets its messenger and localizations from the app's wiring.
void main() {
  const request = ConfirmationRequest(
    title: 'Delete',
    message: 'Continue?',
    confirmLabel: 'Yes',
    cancelLabel: 'No',
  );
  const presenter = MaterialFeedbackPresenter();

  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> expectFeedbackWorks(WidgetTester tester) async {
    presenter.success('Saved');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);

    final answer = presenter.confirm(request);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
  }

  testWidgets('works with a messenger and localizations in the builder', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(),
        localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
        builder: (context, child) => ScaffoldMessenger(child: child!),
      ),
    );

    await expectFeedbackWorks(tester);
  });

  testWidgets('works with a material_ui MaterialApp in the builder', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(),
        builder: (context, child) =>
            MaterialApp(builder: (context, _) => child!),
      ),
    );

    await expectFeedbackWorks(tester);
  });

  testWidgets('without that wiring, messages drop and confirm fails', (
    tester,
  ) async {
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));

    presenter.success('Saved');
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    await expectLater(presenter.confirm(request), throwsFlutterError);
  });
}
