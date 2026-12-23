import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

void main() {
  final form = GlobalKey<FormState>();

  Future<void> show(WidgetTester tester, Widget field) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Form(key: form, child: field),
      ),
    ),
  );

  group('DateFormField', () {
    testWidgets('shows its error, then the picked date', (tester) async {
      DateTime? changed;
      DateTime? saved;
      await show(
        tester,
        DateFormField(
          decoration: const InputDecoration(labelText: 'Start'),
          firstDate: DateTime(2020),
          lastDate: DateTime(2020, 1, 31),
          validator: (date) => date == null ? 'Pick a date' : null,
          onChanged: (date) => changed = date,
          onSaved: (date) => saved = date,
        ),
      );
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Pick a date'), findsOneWidget);

      // Today is after lastDate, so the picker opens on lastDate.
      await tester.tap(find.byType(DateFormField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('15'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('01/15/2020'), findsOneWidget);
      expect(changed, DateTime(2020, 1, 15));

      expect(form.currentState!.validate(), isTrue);
      form.currentState!.save();
      await tester.pumpAndSettle();
      expect(find.text('Pick a date'), findsNothing);
      expect(saved, DateTime(2020, 1, 15));
    });

    testWidgets('does not open when disabled', (tester) async {
      await show(
        tester,
        DateFormField(
          enabled: false,
          initialValue: DateTime(2020, 1, 15),
          firstDate: DateTime(2020),
          lastDate: DateTime(2021),
        ),
      );
      expect(find.text('01/15/2020'), findsOneWidget);
      await tester.tap(find.byType(DateFormField));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
    });
  });

  testWidgets('checkbox and switch fields show an error until they are on', (
    tester,
  ) async {
    final changed = <String, bool>{};
    final saved = <String, bool?>{};
    await show(
      tester,
      Column(
        children: [
          CheckboxFormField(
            title: const Text('Terms'),
            subtitle: const Text('Read them first'),
            validator: (value) => value == true ? null : 'Accept the terms',
            onChanged: (value) => changed['terms'] = value,
            onSaved: (value) => saved['terms'] = value,
          ),
          SwitchFormField(
            title: const Text('Backup'),
            subtitle: const Text('Every night'),
            validator: (value) => value == true ? null : 'Turn on the backup',
            onChanged: (value) => changed['backup'] = value,
            onSaved: (value) => saved['backup'] = value,
          ),
        ],
      ),
    );
    expect(find.text('Read them first'), findsOneWidget);
    expect(find.text('Every night'), findsOneWidget);

    expect(form.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('Read them first'), findsNothing);
    expect(find.text('Accept the terms'), findsOneWidget);
    expect(find.text('Turn on the backup'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).isError, isTrue);

    await tester.tap(find.text('Terms'));
    await tester.tap(find.text('Backup'));
    expect(changed, {'terms': true, 'backup': true});

    expect(form.currentState!.validate(), isTrue);
    form.currentState!.save();
    await tester.pumpAndSettle();
    expect(saved, {'terms': true, 'backup': true});
    expect(find.text('Accept the terms'), findsNothing);
    expect(find.text('Read them first'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testWidgets('disabled checkbox and switch fields keep their value', (
    tester,
  ) async {
    await show(
      tester,
      Column(
        children: [
          CheckboxFormField(
            title: const Text('Terms'),
            initialValue: true,
            enabled: false,
          ),
          SwitchFormField(title: const Text('Backup'), enabled: false),
        ],
      ),
    );
    await tester.tap(find.text('Terms'));
    await tester.tap(find.text('Backup'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });
}
