import 'package:flutter/foundation.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'legacy_session.dart';
import 'session_record.dart';
import 'session_stores.dart';

/// The active session that the stores hold and its secret, or `null` when none
/// is stored. Another isolate can have written them. It changes nothing.
Future<(SessionRecord, String?)?> readStoredSession({
  required Future<void> Function() reload,
  required SessionRecordStore records,
  required SessionSecretStore secrets,
}) async {
  Future<SessionRecord?> active() async {
    await reload();
    final stored = await records.read();
    if (stored == null) return null;
    final record = SessionRecord.decode(stored);
    return record.phase == SessionPhase.active && record.secretKey != null
        ? record
        : null;
  }

  var record = await active();
  if (record == null) return null;
  var secret = await secrets.read(record.secretKey!);
  if (secret == null) {
    // The app may have replaced it meanwhile.
    final next = await active();
    if (next == null) return null;
    if (next.secretKey != record.secretKey) {
      record = next;
      secret = await secrets.read(next.secretKey!);
    }
  }
  return (record, secret);
}

/// Holds the [record] and is the only writer of it and of the secrets.
class SessionVault {
  SessionVault({
    required this.records,
    required this.secrets,
    required this.legacy,
    required this.ownerOf,
    required this.reload,
  });

  final SessionRecordStore records;
  final SessionSecretStore secrets;
  final LegacySession legacy;

  /// The id of a stored user, or `null` when it can't be told.
  final String? Function(Map<String, dynamic> user) ownerOf;

  /// Drops what is cached of the store, see `NimvelloStorage.reload`.
  final Future<void> Function() reload;

  /// What should be stored. It is ahead of the store after a failed [save].
  SessionRecord record = const SessionRecord();

  /// Whether the store holds a record that couldn't be read.
  bool get isUnread => _unread;
  bool _unread = false;

  /// Reads the record, and makes one from what an earlier version stored when
  /// there is none. Throws when either can't be read or written; [record] then
  /// says what is known.
  Future<void> load() async {
    final String? stored;
    try {
      stored = await records.read();
      _unread = false;
    } on StorageException {
      _unread = true;
      rethrow;
    }
    if (stored == null) return _migrate();
    record = SessionRecord.decode(stored);
  }

  Future<void> _migrate() async {
    final user = legacy.user();
    final expiresAt = legacy.expiresAt();
    // Kept when the token can't be moved, so that the user is known to be there.
    final unmigrated = record = user == null
        ? const SessionRecord()
        : SessionRecord(
            phase: SessionPhase.active,
            user: user,
            expiresAt: expiresAt,
            dataOwner: ownerOf(user),
            hasData: true,
          );
    final token = await legacy.tokens.getToken();
    if (user == null) {
      // A token without its user is nobody's. A reinstalled iOS app finds one
      // in the keychain.
      if (token != null || legacy.isStored) await legacy.drop();
      return;
    }
    final sessionId = SessionRecord.newSessionId();
    final key = SessionRecord.secretKeyOf(sessionId, 0);
    await writeSecret(key, token);
    try {
      await save(
        unmigrated.opened(
          sessionId: sessionId,
          rev: 0,
          user: user,
          expiresAt: expiresAt,
          dataOwner: unmigrated.dataOwner,
        ),
      );
    } catch (_) {
      record = unmigrated.withStale([key]);
      await deleteStale();
      rethrow;
    }
    await deleteStale();
  }

  Future<String?> readSecret(String key) => secrets.read(key);

  /// See [readStoredSession].
  Future<(SessionRecord, String?)?> readStored() =>
      readStoredSession(reload: reload, records: records, secrets: secrets);

  /// A session without a secret has nothing under its key.
  Future<void> writeSecret(String key, String? secret) async {
    if (secret != null) await secrets.write(key, secret);
  }

  Future<void> save(SessionRecord next) {
    record = next;
    return records.write(next.encode());
  }

  /// Deletes the secrets that the record doesn't point to anymore, and the keys
  /// of an earlier version. Call it only after the record that says so was
  /// saved. Answers the first failure of the secure storage.
  Future<SecureStorageException?> deleteStale() async {
    SecureStorageException? failure;
    if (!record.isUnmigrated && legacy.isStored) {
      try {
        await legacy.drop();
      } on SecureStorageException catch (error) {
        failure = error;
      } on StorageException catch (error) {
        debugPrint('An old session preference was not removed: $error');
      }
    }
    final stale = record.staleSecrets;
    final left = <String>[];
    for (final key in stale) {
      try {
        await secrets.delete(key);
      } on SecureStorageException catch (error) {
        failure ??= error;
        left.add(key);
      }
    }
    if (left.length != stale.length) {
      record = record.withStale(left);
      if (!record.isUnmigrated) {
        try {
          await records.write(record.encode());
        } on StorageException catch (error) {
          debugPrint('The session record was not saved: $error');
        }
      }
    }
    return failure;
  }

  /// Deletes every secret, the current one too.
  Future<SecureStorageException?> deleteSecrets() {
    record = record.retired();
    return deleteStale();
  }

  /// Goes back to [before] and deletes the [written] secrets. [persisted] says
  /// that the store holds something newer than [before].
  Future<void> rollBack(
    SessionRecord before,
    List<String> written, {
    required bool persisted,
  }) async {
    record = before.withStale([...before.staleSecrets, ...written]);
    if (persisted) {
      try {
        await records.write(record.encode());
      } on StorageException catch (error) {
        debugPrint('The unused session was not removed: $error');
      }
    }
    await deleteStale();
  }
}
