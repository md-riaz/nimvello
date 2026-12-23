import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';

void main() {
  /// Checks that [rules] accept every value of [passes] and refuse every value
  /// of [fails] with [message].
  void check(
    String rules, {
    required List<Object?> passes,
    required List<Object?> fails,
    required String message,
  }) {
    test(rules, () {
      final validator = NimvelloValidator.rules(rules);
      for (final value in passes) {
        expect(validator(value), isNull, reason: '$value should pass');
      }
      for (final value in fails) {
        expect(validator(value), message, reason: '$value should fail');
      }
    });
  }

  group('NimvelloValidator.rules', () {
    check(
      'required',
      passes: ['a', 0, false, DateTime(2026)],
      fails: [null, '', '  '],
      message: 'This field is required.',
    );
    check(
      'accepted',
      passes: [true, 'yes', 'on', '1'],
      fails: [null, '', false, 'no'],
      message: 'This must be accepted.',
    );
    check(
      'email',
      passes: [null, '', 'ada@example.com', ' ada@example.com '],
      fails: ['ada', 'ada@example', 'a da@example.com'],
      message: 'Enter a valid email.',
    );
    check(
      'url',
      passes: ['', 'https://example.com/a?b=c'],
      fails: ['example.com', 'https://', 'a b'],
      message: 'Enter a valid URL.',
    );
    check(
      'date',
      passes: ['', '2026-12-23', DateTime(2026)],
      fails: ['tomorrow', '23/12/2026'],
      message: 'Enter a valid date.',
    );
    check(
      'numeric',
      passes: ['', '12', '-1.5', 3],
      fails: ['12a'],
      message: 'Enter a number.',
    );
    check(
      'integer',
      passes: ['', '12', '-3'],
      fails: ['1.5', 'a'],
      message: 'Enter a whole number.',
    );
    check(
      'alpha_num',
      passes: ['', 'abc123', 'আমি২'],
      fails: ['a b', 'a-b'],
      message: 'Use only letters and numbers.',
    );
    check(
      'digits:4',
      passes: ['', '0123'],
      fails: ['123', '12345', '12a4'],
      message: 'Enter exactly 4 digits.',
    );
    check(
      'in:draft,published',
      passes: ['', 'draft', 'published'],
      fails: ['deleted', 'draft,published'],
      message: 'Choose one of the options.',
    );
    check(
      'min:3',
      passes: ['', 'abc', '100'],
      fails: ['ab', '10'],
      message: 'Minimum length is 3.',
    );
    check(
      'max:3',
      passes: ['', 'abc', '999'],
      fails: ['abcd', '1000'],
      message: 'Maximum length is 3.',
    );
    check(
      'between:2,3',
      passes: ['', 'ab', 'abc'],
      fails: ['a', 'abcd'],
      message: 'Length must be between 2 and 3.',
    );
    check(
      'numeric|min:18',
      passes: ['', '18', '18.5'],
      fails: ['17.9', '9'],
      message: 'Enter a number from 18.',
    );
    check(
      'max:10|integer',
      passes: ['', '10', '-200'],
      fails: ['11'],
      message: 'Enter a number up to 10.',
    );
    check(
      'integer|between:1,5',
      passes: ['', '1', '5'],
      fails: ['0', '6'],
      message: 'Enter a number from 1 to 5.',
    );

    test('reports the first rule that fails', () {
      final validator = NimvelloValidator.rules('required|email|max:12');
      expect(validator(''), 'This field is required.');
      expect(validator('ada'), 'Enter a valid email.');
      expect(validator('ada@example.com'), 'Maximum length is 12.');
      expect(validator('a@b.example'), isNull);
    });

    test('an empty string has no rules', () {
      expect(NimvelloValidator.rules('')(null), isNull);
    });

    test('an unknown rule throws and is named', () {
      expect(
        () => NimvelloValidator.rules('required|emial'),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('"emial"'),
          ),
        ),
      );
    });
  });

  test('the single methods keep their messages', () {
    const validator = NimvelloValidator();
    expect(validator.required(' '), 'This field is required.');
    expect(validator.email('ada'), 'Enter a valid email.');
    expect(validator.min('ab', 3), 'Minimum length is 3.');
    expect(validator.max('abcd', 3), 'Maximum length is 3.');
    expect(validator.confirmed('a', 'b'), 'Values do not match.');
    expect(validator.required('', message: 'Name?'), 'Name?');
    expect(validator.min('ab', 3, message: 'Longer'), 'Longer');
  });
}
