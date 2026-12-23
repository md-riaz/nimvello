import '../localization/localization.dart';

/// Rules for form fields. An app translates a default message by its key, for
/// example `validation.required`.
class NimvelloValidator {
  const NimvelloValidator();

  /// The default message of each rule. `min`, `max` and `between` have a second
  /// message for numbers.
  static const messages = <String, String>{
    'accepted': 'This must be accepted.',
    'alpha_num': 'Use only letters and numbers.',
    'between': 'Length must be between :min and :max.',
    'between.numeric': 'Enter a number from :min to :max.',
    'confirmed': 'Values do not match.',
    'date': 'Enter a valid date.',
    'digits': 'Enter exactly :digits digits.',
    'email': 'Enter a valid email.',
    'in': 'Choose one of the options.',
    'integer': 'Enter a whole number.',
    'max': 'Maximum length is :max.',
    'max.numeric': 'Enter a number up to :max.',
    'min': 'Minimum length is :min.',
    'min.numeric': 'Enter a number from :min.',
    'numeric': 'Enter a number.',
    'required': 'This field is required.',
    'url': 'Enter a valid URL.',
  };

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// A validator from Laravel-style [rules], like `'required|email|max:255'`.
  ///
  /// The rules are `required`, `accepted`, `email`, `url`, `date`, `numeric`,
  /// `integer`, `alpha_num`, `digits:6`, `min:3`, `max:255`, `between:3,20` and
  /// `in:draft,published`. `min`, `max` and `between` compare the number when
  /// `numeric` or `integer` is among the rules, and the length otherwise. An
  /// empty value passes every rule except `required` and `accepted`.
  ///
  /// The validator returns the message of the first rule that fails. Text is
  /// trimmed before the check. Throws an [ArgumentError] for an unknown rule.
  static String? Function(Object?) rules(String rules) {
    final list = [
      for (final rule in rules.split('|'))
        if (rule.isNotEmpty) rule,
    ];
    final numeric = list.contains('numeric') || list.contains('integer');
    final checks = [for (final rule in list) _rule(rule, numeric: numeric)];
    return (value) {
      final text = value?.toString().trim() ?? '';
      for (final check in checks) {
        final message = check(text);
        if (message != null) return message;
      }
      return null;
    };
  }

  static String? Function(String) _rule(String rule, {required bool numeric}) {
    final [name, ...rest] = rule.split(':');
    final args = rest.join(':').split(',');
    num size(String text) =>
        numeric ? num.tryParse(text) ?? double.nan : text.length;

    final bool Function(String) passes = switch (name) {
      'required' => (text) => text.isNotEmpty,
      'accepted' => const {'true', '1', 'on', 'yes'}.contains,
      'email' => _email.hasMatch,
      'url' => (text) {
        final uri = Uri.tryParse(text);
        return uri != null && uri.hasScheme && uri.host.isNotEmpty;
      },
      'date' => (text) => DateTime.tryParse(text) != null,
      'numeric' => (text) => num.tryParse(text) != null,
      'integer' => (text) => int.tryParse(text) != null,
      'alpha_num' => RegExp(r'^[\p{L}\p{M}\p{N}]+$', unicode: true).hasMatch,
      'digits' => RegExp('^\\d{${int.parse(args[0])}}\$').hasMatch,
      'min' => (text) => size(text) >= num.parse(args[0]),
      'max' => (text) => size(text) <= num.parse(args[0]),
      'between' => (text) {
        final length = size(text);
        return length >= num.parse(args[0]) && length <= num.parse(args[1]);
      },
      'in' => args.contains,
      _ => throw ArgumentError('Unknown validation rule "$name".'),
    };
    final values = switch (name) {
      'between' => {'min': args[0], 'max': args[1]},
      _ => {name: args[0]},
    };
    final sized = const {'min', 'max', 'between'}.contains(name);
    final message = numeric && sized ? '$name.numeric' : name;
    final checksEmpty = name == 'required' || name == 'accepted';
    return (text) {
      if (passes(text) || (text.isEmpty && !checksEmpty)) return null;
      return _message(message, values);
    };
  }

  static String _message(String key, [Map<String, Object> values = const {}]) =>
      translate('validation.$key', params: values, fallback: messages[key]);

  String? required(String? value, {String? message}) {
    return value == null || value.trim().isEmpty
        ? message ?? _message('required')
        : null;
  }

  String? email(String? value, {String? message}) {
    if (value == null || value.isEmpty) return null;
    return _email.hasMatch(value) ? null : message ?? _message('email');
  }

  String? min(String? value, int length, {String? message}) {
    if (value == null) return null;
    return value.length < length
        ? message ?? _message('min', {'min': length})
        : null;
  }

  String? max(String? value, int length, {String? message}) {
    if (value == null) return null;
    return value.length > length
        ? message ?? _message('max', {'max': length})
        : null;
  }

  String? confirmed(String? value, String? other, {String? message}) {
    return value == other ? null : message ?? _message('confirmed');
  }
}
