import 'package:flutter/foundation.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_driver.dart';

/// What is stored of a session: its secret in the [TokenStore], its user and
/// expiry in preferences.
class SessionStore {
  SessionStore({required this.storage, required this.tokens});

  static const _userKey = 'velora.auth.user';
  static const _expiresKey = 'velora.auth.expires_at';

  final NimvelloStorage storage;
  final TokenStore tokens;

  /// The stored user, or `null` when nothing stored can be read as one.
  Map<String, dynamic>? user() {
    try {
      return storage.getJson(_userKey);
    } on StorageException catch (error) {
      debugPrint('The stored user could not be read: $error');
      return null;
    }
  }

  DateTime? expiresAt() =>
      DateTime.tryParse(storage.get<String>(_expiresKey) ?? '');

  Future<String?> readSecret() => tokens.getToken();

  Future<void> saveSecret(AuthSession session) async {
    if (session.secret case final secret?) {
      await tokens.setToken(secret);
    } else {
      await tokens.clearToken();
    }
  }

  Future<void> deleteSecret() => tokens.clearToken();

  Future<void> saveUser(Map<String, dynamic> user) =>
      storage.setJson(_userKey, user);

  Future<void> saveExpiry(AuthSession session) async {
    if (session.expiresAt case final expiresAt?) {
      await storage.set(_expiresKey, expiresAt.toIso8601String());
    } else {
      await storage.remove(_expiresKey);
    }
  }

  Future<void> removeUser() async {
    await storage.remove(_userKey);
    await storage.remove(_expiresKey);
  }
}
