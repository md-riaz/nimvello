/// The preferences of the device could not be read or changed, or hold
/// something else than what was asked for.
///
/// A failing secure storage throws a `SecureStorageException` instead.
final class StorageException implements Exception {
  const StorageException(this.key, this.cause);

  /// The preference concerned, or `null` when it was all of them.
  final String? key;

  /// What went wrong, such as a `PlatformException` or a `FormatException`.
  final Object cause;

  @override
  String toString() => key == null
      ? 'Preferences failed: $cause'
      : 'The preference "$key" failed: $cause';
}
