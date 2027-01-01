import 'package:nimvello_core/nimvello_core.dart';

import '../core/facade.dart';
import '../localization/localization.dart';

/// The text of a failure for the user.
extension NimvelloFailureMessage on NimvelloFailure {
  /// What `NimvelloConfig.errorFormatter` says of this failure, else a text by
  /// its kind, in the current language.
  ///
  /// The text never holds the `cause`. An app translates it with the keys under
  /// `failure.` in `lang/<locale>.json`, such as `failure.network`.
  String get message {
    final custom = Nimvello.isBooted
        ? Nimvello.config.errorFormatter?.call(this)
        : null;
    if (custom != null) return custom;
    final (key, text) = switch (this) {
      NetworkFailure() => (
        'network',
        'Could not reach the server. Check your connection.',
      ),
      TimeoutFailure() => ('timeout', 'The server took too long to answer.'),
      UnauthorizedFailure(statusCode: 403) => (
        'forbidden',
        'You are not allowed to do that.',
      ),
      UnauthorizedFailure() => (
        'unauthorized',
        'Your sign-in was not accepted. Sign in again.',
      ),
      ValidationFailure() => (
        'validation',
        'Please check the information you entered.',
      ),
      ServerFailure(statusCode: 404) => (
        'not_found',
        'That could not be found.',
      ),
      ServerFailure() => (
        'server',
        'The server could not handle the request. Try again later.',
      ),
      StorageUnavailableFailure() => (
        'storage',
        'The storage of this device could not be used.',
      ),
      UnexpectedFailure() => ('unexpected', 'Something went wrong.'),
    };
    return translate('failure.$key', fallback: text);
  }
}
