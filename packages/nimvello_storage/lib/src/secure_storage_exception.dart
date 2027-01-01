import 'package:nimvello_core/nimvello_core.dart';

/// What was asked of the secure storage when it failed.
enum SecureStorageOperation { read, write, delete }

/// The platform's secure storage (Keychain, Keystore, the Linux Secret
/// Service, ...) could not do what was asked: there is none, it is locked, or
/// what it holds can't be decrypted.
///
/// It never means that there is no value. A read that fails says nothing about
/// what is stored, so don't delete or overwrite anything because of it.
final class SecureStorageException implements FailureSource {
  const SecureStorageException(this.operation, this.cause);

  final SecureStorageOperation operation;

  /// What the platform reported, such as a `PlatformException`.
  final Object cause;

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      StorageUnavailableFailure(this, stackTrace);

  @override
  String toString() =>
      'Secure storage could not ${operation.name} a value: $cause';
}
