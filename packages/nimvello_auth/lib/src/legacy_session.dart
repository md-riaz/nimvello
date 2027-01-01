import 'package:flutter/foundation.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

/// What earlier versions stored of a session: one token slot and two
/// preferences. Only read to move it into the session record.
class LegacySession {
  const LegacySession({required this.storage, required this.tokens});

  static const userKey = 'velora.auth.user';
  static const expiresKey = 'velora.auth.expires_at';

  final NimvelloStorage storage;
  final TokenStore tokens;

  bool get isStored =>
      storage.get<Object>(userKey) != null ||
      storage.get<Object>(expiresKey) != null;

  /// The stored user, or `null` when nothing stored can be read as one.
  Map<String, dynamic>? user() {
    try {
      return storage.getJson(userKey);
    } on StorageException catch (error) {
      debugPrint('The stored user could not be read: $error');
      return null;
    }
  }

  DateTime? expiresAt() =>
      DateTime.tryParse(storage.get<String>(expiresKey) ?? '');

  /// The token goes first: while it can't be deleted, the user stays, and with
  /// it the reason to try again.
  Future<void> drop() async {
    await tokens.clearToken();
    await storage.remove(userKey);
    await storage.remove(expiresKey);
  }
}
