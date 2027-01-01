import 'dart:async';

/// Why an operation failed, as a closed set that a `switch` can cover.
///
/// [NimvelloFailure.from] turns anything that was thrown into exactly one of
/// these. [cause] and [stackTrace] are for logs: never show them to the user.
sealed class NimvelloFailure implements Exception {
  const NimvelloFailure(this.cause, [this.stackTrace]);

  /// The failure of [error]: [error] itself when it already is one, what a
  /// [FailureSource] says of itself, [TimeoutFailure] for a [TimeoutException],
  /// and [UnexpectedFailure] for everything else.
  factory NimvelloFailure.from(Object error, [StackTrace? stackTrace]) =>
      switch (error) {
        NimvelloFailure() => error,
        FailureSource() => error.toFailure(stackTrace),
        TimeoutException() => TimeoutFailure(error, stackTrace),
        _ => UnexpectedFailure(error, stackTrace),
      };

  /// What was thrown.
  final Object cause;

  /// Where it was thrown, when the caller passed it on.
  final StackTrace? stackTrace;

  @override
  String toString() => '$runtimeType: $cause';
}

/// The server could not be reached.
final class NetworkFailure extends NimvelloFailure {
  const NetworkFailure(super.cause, [super.stackTrace]);
}

/// No answer came in time. A write may have reached the server all the same.
final class TimeoutFailure extends NimvelloFailure {
  const TimeoutFailure(super.cause, [super.stackTrace]);
}

/// The session is over, or the server does not let this user do it.
final class UnauthorizedFailure extends NimvelloFailure {
  const UnauthorizedFailure(super.cause, [super.stackTrace, this.statusCode]);

  /// 401 or 403, or `null` when no response said so.
  final int? statusCode;
}

/// What was sent is not valid.
final class ValidationFailure extends NimvelloFailure {
  const ValidationFailure(
    super.cause, [
    super.stackTrace,
    this.errors = const {},
  ]);

  /// The messages by field name. Empty when none were given.
  final Map<String, List<String>> errors;
}

/// The server answered with an error status that none of the above covers.
final class ServerFailure extends NimvelloFailure {
  const ServerFailure(super.cause, [super.stackTrace, this.statusCode]);

  final int? statusCode;
}

/// The storage of the device could not be used.
final class StorageUnavailableFailure extends NimvelloFailure {
  const StorageUnavailableFailure(super.cause, [super.stackTrace]);
}

/// Anything else, such as a bug or an answer that could not be read.
final class UnexpectedFailure extends NimvelloFailure {
  const UnexpectedFailure(super.cause, [super.stackTrace]);
}

/// An exception that knows which [NimvelloFailure] it is. An exception of your
/// own implements it to be anything other than [UnexpectedFailure].
abstract interface class FailureSource implements Exception {
  /// The failure of this exception, with it as the `cause`.
  NimvelloFailure toFailure([StackTrace? stackTrace]);
}
