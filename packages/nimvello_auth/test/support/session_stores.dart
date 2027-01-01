import 'dart:async';

import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

const recordKey = 'nimvello.auth.session';

/// The session record that [storage] holds.
Map<String, dynamic>? storedRecord(NimvelloStorage storage) =>
    storage.getJson(recordKey);

Map<String, dynamic>? storedUser(NimvelloStorage storage) =>
    storedRecord(storage)?['user'] as Map<String, dynamic>?;

/// The key of the secret that the record of [storage] points to.
String? secretKey(NimvelloStorage storage) {
  final record = storedRecord(storage);
  final id = record?['sessionId'];
  return id == null ? null : 'nimvello.auth.secret.$id.${record!['rev']}';
}

/// A secret store that can be locked, and whose next write can be held. It is
/// also the [TokenStore] of an earlier version.
class MemorySecrets implements SessionSecretStore, TokenStore {
  final values = <String, String>{};
  String? token;
  bool locked = false;
  Completer<void>? gate;

  /// Completes the next read of any key instead of [values].
  Completer<String?>? slowRead;

  void _open(SecureStorageOperation operation) {
    if (locked) throw SecureStorageException(operation, 'locked');
  }

  @override
  Future<String?> read(String key) async {
    _open(SecureStorageOperation.read);
    return slowRead?.future ?? values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    _open(SecureStorageOperation.write);
    final held = gate;
    gate = null;
    await held?.future;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _open(SecureStorageOperation.delete);
    values.remove(key);
  }

  @override
  Future<String?> getToken() async {
    _open(SecureStorageOperation.read);
    return token;
  }

  @override
  Future<void> setToken(String value) async {
    _open(SecureStorageOperation.write);
    token = value;
  }

  @override
  Future<void> clearToken() async {
    _open(SecureStorageOperation.delete);
    token = null;
  }
}
