import 'failure.dart';

/// What an operation came to: a [Success] with its value, or a [Failed] with
/// the reason.
///
/// ```dart
/// switch (result) {
///   case Success(:final value):
///     show(value);
///   case Failed(:final failure):
///     log(failure.cause, failure.stackTrace);
/// }
/// ```
sealed class Result<T> {
  const Result();
}

final class Success<T> extends Result<T> {
  const Success(this.value);

  final T value;
}

final class Failed<T> extends Result<T> {
  const Failed(this.failure);

  final NimvelloFailure failure;
}
