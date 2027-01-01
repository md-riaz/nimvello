import 'dart:convert';

import 'json_object.dart';
import 'secure_storage_exception.dart';
import 'storage.dart';
import 'storage_exception.dart';

/// A [NimvelloStorage] that keeps everything in memory.
///
/// ```dart
/// final storage = FakeStorage();
/// await Nimvello.testBoot(storage: storage);
/// storage.secureFailure = 'locked keyring';
/// ```
class FakeStorage implements NimvelloStorage {
  static const _tokenKey = 'velora.auth.token';

  final _values = <String, Object>{};
  final _secureValues = <String, String>{};

  /// While set, every change, [reload] and [fetchString] of the preferences
  /// throws a
  /// [StorageException] with this as its cause.
  Object? failure;

  /// While set, every method on secure values and the token throws a
  /// [SecureStorageException] with this as its cause.
  Object? secureFailure;

  void _change(String? key) {
    if (failure case final cause?) throw StorageException(key, cause);
  }

  void _open(SecureStorageOperation operation) {
    if (secureFailure case final cause?) {
      throw SecureStorageException(operation, cause);
    }
  }

  @override
  Future<void> reload() async => _change(null);

  @override
  Future<String?> fetchString(String key) async {
    _change(key);
    return _values[key] as String?;
  }

  @override
  Future<void> set(String key, Object value) async {
    if (value is String || value is int || value is double || value is bool) {
      _change(key);
      _values[key] = value;
    } else if (value is List<String>) {
      _change(key);
      _values[key] = List<String>.of(value);
    } else {
      await setJson(key, value);
    }
  }

  @override
  T? get<T>(String key) => _values[key] as T?;

  @override
  Future<void> remove(String key) async {
    _change(key);
    _values.remove(key);
  }

  @override
  Future<void> clear() async {
    _change(null);
    _values.clear();
  }

  @override
  Future<void> setJson(String key, Object? value) async {
    final json = jsonEncode(value);
    _change(key);
    _values[key] = json;
  }

  @override
  Map<String, dynamic>? getJson(String key) =>
      decodeJsonObject(key, _values[key]);

  @override
  Future<void> setSecure(String key, String value) async {
    _open(SecureStorageOperation.write);
    _secureValues[key] = value;
  }

  @override
  Future<String?> getSecure(String key) async {
    _open(SecureStorageOperation.read);
    return _secureValues[key];
  }

  @override
  Future<void> removeSecure(String key) async {
    _open(SecureStorageOperation.delete);
    _secureValues.remove(key);
  }

  @override
  Future<void> setToken(String token) => setSecure(_tokenKey, token);

  @override
  Future<String?> getToken() => getSecure(_tokenKey);

  @override
  Future<void> clearToken() => removeSecure(_tokenKey);
}
