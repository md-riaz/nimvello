import 'package:nimvello_core/nimvello_core.dart';

/// The preferences of the device could not be read or changed, or hold
/// something else than what was asked for.
///
/// A failing secure storage throws a `SecureStorageException` instead.
final class StorageException implements FailureSource {
  const StorageException(this.key, this.cause);

  /// The preference concerned, or `null` when it was all of them.
  final String? key;

  /// What went wrong, such as a `PlatformException` or a `FormatException`.
  final Object cause;

  /// A value that is not what was asked for is a bug or broken data, not a
  /// storage that can't be used.
  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      cause is FormatException || cause is TypeError
      ? UnexpectedFailure(this, stackTrace)
      : StorageUnavailableFailure(this, stackTrace);

  @override
  String toString() => key == null
      ? 'Preferences failed: $cause'
      : 'The preference "$key" failed: $cause';
}
