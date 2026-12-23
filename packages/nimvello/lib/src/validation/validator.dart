import '../localization/localization.dart';

/// Rules for form fields. An app translates a default message by its key, for
/// example `validation.required`.
class NimvelloValidator {
  const NimvelloValidator();

  String? required(String? value, {String? message}) {
    return value == null || value.trim().isEmpty
        ? message ?? _message('required', 'This field is required.')
        : null;
  }

  String? email(String? value, {String? message}) {
    if (value == null || value.isEmpty) return null;
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
    return valid ? null : message ?? _message('email', 'Enter a valid email.');
  }

  String? min(String? value, int length, {String? message}) {
    if (value == null) return null;
    return value.length < length
        ? message ??
              _message('min', 'Minimum length is :min.', {'min': length})
        : null;
  }

  String? max(String? value, int length, {String? message}) {
    if (value == null) return null;
    return value.length > length
        ? message ??
              _message('max', 'Maximum length is :max.', {'max': length})
        : null;
  }

  String? confirmed(String? value, String? other, {String? message}) {
    return value == other
        ? null
        : message ?? _message('confirmed', 'Values do not match.');
  }

  static String _message(
    String rule,
    String text, [
    Map<String, Object> params = const {},
  ]) => translate('validation.$rule', params: params, fallback: text);
}
