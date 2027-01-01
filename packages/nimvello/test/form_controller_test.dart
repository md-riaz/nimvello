import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

class _SignUpController extends NimvelloFormController {
  final name = TextEditingController();
  final email = TextEditingController();
  Map<String, List<String>> refusal = {};
  int requests = 0;

  Future<void> save() async {
    if (!validateForm()) return;
    await run(() async {
      requests++;
      if (refusal.isEmpty) return;
      throw ApiException(
        message: 'The given data was invalid.',
        statusCode: 422,
        errors: refusal,
      );
    });
  }
}

class _RecordingFeedback implements FeedbackPresenter {
  final errors = <String>[];

  @override
  void success(String message) {}

  @override
  void error(String message) => errors.add(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async => true;
}

void main() {
  late _RecordingFeedback feedback;

  setUp(() async {
    feedback = _RecordingFeedback();
    await Nimvello.testBoot(feedback: feedback);
  });
  tearDown(Nimvello.reset);

  testWidgets('a 422 shows under its field until the form is sent again', (
    tester,
  ) async {
    final controller = _SignUpController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: controller.formKey,
            child: Column(
              children: [
                TextFormField(
                  key: const Key('name'),
                  controller: controller.name,
                  validator: controller.rules('name', 'required'),
                ),
                TextFormField(
                  key: const Key('email'),
                  controller: controller.email,
                  validator: controller.rules('email', 'required|email'),
                ),
                TextButton(
                  onPressed: controller.save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Finder under(String field, String message) => find.descendant(
      of: find.byKey(Key(field)),
      matching: find.text(message),
    );
    Future<void> save() async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byKey(const Key('email')), 'ada');
    await save();
    expect(under('name', 'This field is required.'), findsOneWidget);
    expect(under('email', 'Enter a valid email.'), findsOneWidget);
    expect(controller.requests, 0);

    await tester.enterText(find.byKey(const Key('name')), 'Ada');
    await tester.enterText(find.byKey(const Key('email')), 'ada@example.com');
    controller.refusal = const {
      'email': ['Already taken.', 'Also too long.'],
    };
    await save();
    expect(controller.requests, 1);
    expect(under('email', 'Already taken.'), findsOneWidget);
    expect(find.text('Already taken.'), findsOneWidget);
    expect(find.text('This field is required.'), findsNothing);
    expect(feedback.errors, ['Please check the information you entered.']);

    controller.refusal = {};
    await save();
    expect(controller.requests, 2);
    expect(find.text('Already taken.'), findsNothing);
    expect(controller.errors, isEmpty);
  });

  test('run() keeps field errors and forgets the previous ones', () async {
    final controller = _SignUpController();
    controller.setErrors(const {
      'name': ['Old.'],
    });

    // No form is mounted here.
    await controller.run<void>(
      () async => throw const ApiException(
        message: 'Invalid.',
        errors: {
          'email': ['Already taken.'],
        },
      ),
    );
    expect(controller.firstError('name'), isNull);
    expect(controller.firstError('email'), 'Already taken.');
    expect(controller.failure, isA<ValidationFailure>());

    await controller.run<void>(() async {});
    expect(controller.errors, isEmpty);
    expect(controller.validateForm(), isFalse);
  });

  test('a run that succeeds keeps the field errors of one beside it', () async {
    final controller = _SignUpController();
    final first = Completer<void>();
    final second = Completer<void>();
    final failing = controller.run(() => first.future, reportError: false);
    final succeeding = controller.run(() => second.future);

    first.completeError(
      const ApiException(
        message: 'Invalid.',
        statusCode: 422,
        errors: {
          'email': ['Already taken.'],
        },
      ),
    );
    await failing;
    second.complete();
    await succeeding;

    expect(controller.firstError('email'), 'Already taken.');
    expect(controller.failure, isA<ValidationFailure>());
  });

  test('rules() fits fields of any type', () {
    final controller = _SignUpController();
    final FormFieldValidator<bool> terms = controller.rules(
      'terms',
      'accepted',
    );
    final FormFieldValidator<DateTime> birthday = controller.rules('birthday');

    expect(terms(false), 'This must be accepted.');
    expect(terms(true), isNull);
    expect(birthday(null), isNull);
    controller.setErrors({
      'birthday': ['Too young.'],
    });
    expect(birthday(DateTime(2026)), 'Too young.');
  });
}
