import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'auth_driver.dart';

/// [ending] until the cleanup of a session that ends has returned.
enum SessionPhase { none, active, ending }

/// The one stored record of the session. Its secret is stored apart, under
/// [secretKey], which is new for every write, also for two writers of one
/// revision, so that no write replaces a secret.
@immutable
class SessionRecord {
  const SessionRecord({
    this.phase = SessionPhase.none,
    this.sessionId,
    this.rev = 0,
    this.secretKey,
    this.endReason,
    this.hasLegacy = false,
    this.user,
    this.expiresAt,
    this.dataOwner,
    this.hasData = false,
    this.pendingCleanup = const [],
    this.staleSecrets = const [],
  });

  /// What can't be read as a record counts as none.
  factory SessionRecord.decode(String stored) {
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      return SessionRecord(
        phase: SessionPhase.values.byName(json['phase'] as String),
        sessionId: json['sessionId'] as String?,
        rev: json['rev'] as int? ?? 0,
        secretKey: json['secretKey'] as String?,
        endReason: AuthEnd.values.asNameMap()[json['endReason']],
        hasLegacy: json['hasLegacy'] as bool? ?? false,
        user: json['user'] as Map<String, dynamic>?,
        expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
        dataOwner: json['dataOwner'] as String?,
        hasData:
            json['hasData'] as bool? ??
            (json['dataOwner'] != null || json['user'] != null),
        pendingCleanup: [...?(json['pendingCleanup'] as List?)?.cast<String>()],
        staleSecrets: [...?(json['staleSecrets'] as List?)?.cast<String>()],
      );
    } catch (error) {
      debugPrint('The stored session record could not be read: $error');
      return const SessionRecord();
    }
  }

  final SessionPhase phase;
  final String? sessionId;
  final int rev;

  /// Where the secret is, or `null` without a session or once it is to be
  /// deleted.
  final String? secretKey;

  /// Why the server ended a session that is [SessionPhase.ending], or `null`
  /// when the user did.
  final AuthEnd? endReason;

  /// Whether the keys of an earlier version are still to be deleted. Without
  /// it, keys that are there were written since by an app rolled back to it.
  final bool hasLegacy;

  final Map<String, dynamic>? user;
  final DateTime? expiresAt;

  /// Whether a user's data may be on this device. It can outlive the session.
  final bool hasData;

  /// Whose, or `null` when that can't be told.
  final String? dataOwner;

  /// The logout hooks that did not finish clearing it.
  final List<String> pendingCleanup;

  /// Secrets that are still to be deleted.
  final List<String> staleSecrets;

  /// A key that nothing was written under yet.
  static String newSecretKey(String sessionId, int rev) =>
      'nimvello.auth.secret.$sessionId.$rev.${_random(4)}';

  static String newSessionId() => _random(16);

  static String _random(int bytes) {
    final random = Random.secure();
    return [
      for (var i = 0; i < bytes; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// Read from the keys of an earlier version and not yet stored as a record:
  /// its secret is still in their token slot.
  bool get isUnmigrated => phase == SessionPhase.active && sessionId == null;

  String encode() => jsonEncode({
    'phase': phase.name,
    'sessionId': sessionId,
    'rev': rev,
    'secretKey': secretKey,
    'endReason': endReason?.name,
    'hasLegacy': hasLegacy,
    'user': user,
    'expiresAt': expiresAt?.toIso8601String(),
    'dataOwner': dataOwner,
    'hasData': hasData,
    'pendingCleanup': pendingCleanup,
    'staleSecrets': staleSecrets,
  });

  /// This record with the session of [sessionId] in it.
  SessionRecord opened({
    required String sessionId,
    required int rev,
    required String secretKey,
    required Map<String, dynamic> user,
    required DateTime? expiresAt,
    required String? dataOwner,
  }) => SessionRecord(
    phase: SessionPhase.active,
    sessionId: sessionId,
    rev: rev,
    secretKey: secretKey,
    hasLegacy: hasLegacy,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    hasData: true,
    pendingCleanup: pendingCleanup,
    staleSecrets: [
      ...staleSecrets,
      if (this.secretKey case final key? when key != secretKey) key,
    ],
  );

  SessionRecord withUser(Map<String, dynamic> user, String? dataOwner) =>
      _copy(user: user, dataOwner: dataOwner);

  SessionRecord withStale(List<String> staleSecrets) =>
      _copy(staleSecrets: staleSecrets);

  /// With the keys of an earlier version still to be deleted.
  SessionRecord withLegacy() => _copy(hasLegacy: true);

  /// After the keys of an earlier version were deleted.
  SessionRecord withoutLegacy() => _copy(hasLegacy: false);

  SessionRecord ending(AuthEnd? reason) => SessionRecord(
    phase: SessionPhase.ending,
    sessionId: sessionId,
    rev: rev,
    secretKey: secretKey,
    endReason: reason,
    hasLegacy: hasLegacy,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    hasData: hasData,
    pendingCleanup: pendingCleanup,
    staleSecrets: staleSecrets,
  );

  SessionRecord _copy({
    Map<String, dynamic>? user,
    String? dataOwner,
    bool? hasLegacy,
    List<String>? pendingCleanup,
    List<String>? staleSecrets,
  }) => SessionRecord(
    phase: phase,
    sessionId: sessionId,
    rev: rev,
    secretKey: secretKey,
    endReason: endReason,
    hasLegacy: hasLegacy ?? this.hasLegacy,
    user: user ?? this.user,
    expiresAt: expiresAt,
    dataOwner: dataOwner ?? this.dataOwner,
    hasData: hasData,
    pendingCleanup: pendingCleanup ?? this.pendingCleanup,
    staleSecrets: staleSecrets ?? this.staleSecrets,
  );

  /// Without a secret of its own: it is to be deleted.
  SessionRecord retired() => SessionRecord(
    phase: phase,
    sessionId: sessionId,
    rev: rev,
    endReason: endReason,
    hasLegacy: hasLegacy,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    hasData: hasData,
    pendingCleanup: pendingCleanup,
    staleSecrets: [...staleSecrets, ?secretKey],
  );

  /// Without a session. [unclean] says that the owner's data may still be there,
  /// and [pending] which hooks are left to clear it.
  SessionRecord ended({required bool unclean, List<String>? pending}) {
    final keep = unclean && hasData;
    return SessionRecord(
      hasLegacy: hasLegacy,
      dataOwner: keep ? dataOwner : null,
      hasData: keep,
      pendingCleanup: keep ? pending ?? pendingCleanup : const [],
      staleSecrets: retired().staleSecrets,
    );
  }

  /// Without a session, on a device that may hold the data of two users: nobody
  /// is its owner, so that whoever signs in next has it cleared.
  SessionRecord unowned() => SessionRecord(
    hasLegacy: hasLegacy,
    hasData: true,
    pendingCleanup: pendingCleanup,
    staleSecrets: retired().staleSecrets,
  );

  /// After [hook] finished clearing late.
  SessionRecord recovered(String hook) {
    final left = [
      for (final pending in pendingCleanup)
        if (pending != hook) pending,
    ];
    if (left.length == pendingCleanup.length) return this;
    // With nothing left and no session, nobody's data is there anymore.
    if (left.isEmpty && phase == SessionPhase.none) {
      return ended(unclean: false);
    }
    return _copy(pendingCleanup: left);
  }

  /// [next], which another writer stored, with what is still to be deleted of
  /// this record, whose secret it replaced.
  SessionRecord followedBy(SessionRecord next) => next._copy(
    hasLegacy: next.hasLegacy || hasLegacy,
    staleSecrets: {
      ...next.staleSecrets,
      ...staleSecrets,
      if (secretKey case final key? when key != next.secretKey) key,
    }.toList(),
  );
}
