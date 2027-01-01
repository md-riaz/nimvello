import 'package:nimvello_storage/nimvello_storage.dart';

/// Where the secrets of sessions are kept. Every session revision has a key of
/// its own, and no key is written twice.
///
/// Every method throws a `SecureStorageException` when the store can't be used.
/// `null` from [read] means that there is no value, never that it couldn't be
/// read.
abstract interface class SessionSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Where the one record of the session is kept. A [write] replaces it as a
/// whole or not at all, also when the process dies during it, and [read]
/// answers exactly what was written: that tells another writer's record apart.
///
/// Both methods throw a `StorageException` when the store can't be used.
abstract interface class SessionRecordStore {
  /// The stored record, or `null` when none was ever written. It is what is
  /// stored now, also when another isolate wrote it.
  Future<String?> read();

  Future<void> write(String record);
}

/// The secrets in the secure values of a [NimvelloStorage].
class StorageSecretStore implements SessionSecretStore {
  const StorageSecretStore(this.storage);

  final NimvelloStorage storage;

  @override
  Future<String?> read(String key) => storage.getSecure(key);

  @override
  Future<void> write(String key, String value) => storage.setSecure(key, value);

  @override
  Future<void> delete(String key) => storage.removeSecure(key);
}

/// The record in the preferences of a [NimvelloStorage].
class PreferenceSessionRecordStore implements SessionRecordStore {
  const PreferenceSessionRecordStore(this.storage);

  static const key = 'nimvello.auth.session';

  final NimvelloStorage storage;

  @override
  Future<String?> read() => storage.fetchString(key);

  @override
  Future<void> write(String record) => storage.set(key, record);
}
