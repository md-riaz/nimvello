import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'controller.dart';
import 'validator.dart';

/// A [NimvelloController] for a screen with a [Form].
///
/// Give the form [formKey] and each field a validator from [rules]. Then a 422
/// from the server during [run] shows its messages under the fields:
///
/// ```dart
/// Form(
///   key: controller.formKey,
///   child: TextFormField(
///     controller: controller.email,
///     validator: controller.rules('email', 'required|email'),
///   ),
/// )
///
/// Future<void> save() async {
///   if (!validateForm()) return;
///   await run(() => service.store({'email': email.text}));
/// }
/// ```
abstract class NimvelloFormController extends NimvelloController {
  final formKey = GlobalKey<FormState>();

  /// The server's messages by field name.
  final RxMap<String, List<String>> errors = <String, List<String>>{}.obs;

  void setErrors(Map<String, List<String>> newErrors) {
    // A copy, because the map assigned here is the one clearErrors() empties.
    errors.assignAll({...newErrors});
  }

  String? firstError(String field) => errors[field]?.firstOrNull;

  void clearErrors() => errors.clear();

  /// A validator for the form field that the server calls [field].
  ///
  /// Returns the message of the first of [rules] that fails, and otherwise the
  /// server's first message for [field]. See [NimvelloValidator.rules].
  String? Function(Object?) rules(String field, [String rules = '']) {
    final validator = NimvelloValidator.rules(rules);
    return (value) => validator(value) ?? firstError(field);
  }

  /// Checks every field of the form and shows the messages. Forgets the
  /// server's messages first, so that a corrected form can be sent again.
  bool validateForm() {
    clearErrors();
    return formKey.currentState?.validate() ?? false;
  }

  /// Like [NimvelloController.run]. When [task] fails with field messages, as
  /// Laravel's 422 does, they also appear under the fields of the form.
  @override
  Future<T?> run<T>(
    Future<T> Function() task, {
    String? successMessage,
    String? errorMessage,
    bool reportError = true,
    bool rethrowError = false,
  }) {
    clearErrors();
    return super.run<T>(
      () async {
        try {
          return await task();
        } on ApiException catch (exception) {
          if (exception.errors.isNotEmpty) {
            setErrors(exception.errors);
            formKey.currentState?.validate();
          }
          rethrow;
        }
      },
      successMessage: successMessage,
      errorMessage: errorMessage,
      reportError: reportError,
      rethrowError: rethrowError,
    );
  }
}
