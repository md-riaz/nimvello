import 'token_store.dart';

/// App data, secure values and the auth token. [StorageService] is the one the
/// app runs on, and `FakeStorage` of `package:nimvello_storage/testing.dart`
/// stands in for it in tests.
///
/// Preferences are plain text on the device. [set], [setJson], [remove],
/// [clear], [reload] and [fetchString] throw a `StorageException` when the platform can't do
/// it. After a failed write, call [reload] before trusting what [get] says.
///
/// Secure values and the token are in the platform's secure storage. Their
/// methods throw a `SecureStorageException` when it can't be used.
abstract interface class NimvelloStorage implements TokenStore {
  /// Stores a `String`, `int`, `double`, `bool` or `List<String>` as it is, and
  /// anything else as JSON, like [setJson].
  Future<void> set(String key, Object value);

  /// The stored value, or `null` when there is none. Asking for another type
  /// than what is stored is an error.
  T? get<T>(String key);

  Future<void> remove(String key);

  /// Removes all preferences. Secure values stay.
  Future<void> clear();

  Future<void> setJson(String key, Object? value);

  /// The stored JSON object, or `null` when there is none. Throws a
  /// `StorageException` when what is stored is not a JSON object.
  Map<String, dynamic>? getJson(String key);

  /// Reads anew what another isolate may have written. It replaces what is
  /// cached of every key, so a write that is still on its way can be lost to
  /// [get]. To read one string that another isolate shares, use [fetchString].
  Future<void> reload();

  /// The string that is stored under [key] now, also when another isolate
  /// wrote it. Unlike [reload] it changes nothing of what [get] answers.
  Future<String?> fetchString(String key);

  Future<void> setSecure(String key, String value);

  /// The secure value, or `null` when there is none.
  Future<String?> getSecure(String key);

  Future<void> removeSecure(String key);
}
