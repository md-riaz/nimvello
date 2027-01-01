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

  /// What the store held when this instance last read or wrote it.
  String? _seen;

  /// Reads the record, and makes one from what an earlier version stored when
  /// there is none, or when an app rolled back to it signed in since. Throws
  /// when either can't be read or written; [record] then says what is known.
  Future<void> load() async {
    final String? stored;
    try {
      stored = await records.read();
      _unread = false;
    } on StorageException {
      _unread = true;
      rethrow;
    }
    if (stored == null) return _migrate(const SessionRecord());
    _seen = stored;
    record = SessionRecord.decode(stored);
    if (legacy.isStored && !record.hasLegacy) await _takeLegacy();
  }

  /// An earlier version stored a session after this record was written: the
  /// app was rolled back, and now runs this version again.
  Future<void> _takeLegacy() async {
    final user = legacy.user();
    // A leftover that is nobody's: deleteStale() removes it.
    if (user == null) {
      record = record.withLegacy();
      return;
    }
    final owner = ownerOf(user);
    if (!record.hasData || (owner != null && owner == record.dataOwner)) {
      return _migrate(record);
    }
    // Neither session can be opened without showing one user the other's data.
    await save(record.withLegacy().unowned());
  }

  /// Takes over what another writer over the same stores, such as a background
  /// isolate, saved since. Throws when the record can't be read.
  Future<void> sync() async {
    await reload();
    if (_unread) return load();
    final stored = await records.read();
    if (stored == null || stored == _seen) return;
    _seen = stored;
    adopt(SessionRecord.decode(stored));
  }

  /// Goes on from [stored], which another writer stored.
  void adopt(SessionRecord stored) => record = record.followedBy(stored);

  Future<void> _migrate(SessionRecord previous) async {
    final user = legacy.user();
    final expiresAt = legacy.expiresAt();
    // Kept when the token can't be moved, so that the user is known to be there.
    final unmigrated = record = user == null
        ? const SessionRecord()
        : SessionRecord(
            phase: SessionPhase.active,
            hasLegacy: true,
            user: user,
            expiresAt: expiresAt,
            dataOwner: ownerOf(user),
            hasData: true,
            pendingCleanup: previous.pendingCleanup,
            staleSecrets: previous.retired().staleSecrets,
          );
    final token = await legacy.tokens.getToken();
    if (user == null) {
      // A token without its user is nobody's. A reinstalled iOS app finds one
      // in the keychain.
      if (token != null || legacy.isStored) await legacy.drop();
      return;
    }
    final sessionId = SessionRecord.newSessionId();
    final key = SessionRecord.newSecretKey(sessionId, 0);
    await writeSecret(key, token);
    try {
      await save(
        unmigrated.opened(
          sessionId: sessionId,
          rev: 0,
          secretKey: key,
          user: user,
          expiresAt: expiresAt,
          dataOwner: unmigrated.dataOwner,
        ),
      );
    } catch (_) {
      record = unmigrated.withStale([...unmigrated.staleSecrets, key]);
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

  /// Stores [next]. It throws, and changes nothing in the store, when the
  /// stored record was never read or another writer changed it since: call
  /// [sync] before [next] is made from [record].
  Future<void> save(SessionRecord next) {
    record = next;
    return _write();
  }

  Future<void> _write() async {
    await reload();
    final stored = _unread ? null : await records.read();
    if (_unread || (stored != null && stored != _seen)) {
      throw const StorageException(
        PreferenceSessionRecordStore.key,
        'The stored record has not been read',
      );
    }
    final next = record.encode();
    await records.write(next);
    _seen = next;
  }

  /// Deletes a secret that no record was pointed at. One that stays is nobody's.
  Future<void> deleteSecret(String key) async {
    try {
      await secrets.delete(key);
    } on SecureStorageException catch (error) {
      debugPrint('An unused secret was not removed: $error');
    }
  }

  /// Deletes the secrets that the record doesn't point to anymore, and the keys
  /// of an earlier version. Call it only after the record that says so was
  /// saved. Answers the first failure of the secure storage.
  Future<SecureStorageException?> deleteStale() async {
    SecureStorageException? failure;
    var dropped = false;
    if (record.hasLegacy && !record.isUnmigrated) {
      try {
        await legacy.drop();
        dropped = true;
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
    if (left.length != stale.length || dropped) {
      record = record.withStale(left);
      if (dropped) record = record.withoutLegacy();
      if (!record.isUnmigrated) {
        try {
          await _write();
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
        await _write();
      } on StorageException catch (error) {
        debugPrint('The unused session was not removed: $error');
      }
    }
    await deleteStale();
  }
}
