import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// [ending] until the cleanup of a session that ends has returned.
enum SessionPhase { none, active, ending }

/// The one stored record of the session. Its secret is stored apart, under
/// [secretKey], which is new for every revision, so that no write replaces a
/// secret.
@immutable
class SessionRecord {
  const SessionRecord({
    this.phase = SessionPhase.none,
    this.sessionId,
    this.rev = 0,
    this.user,
    this.expiresAt,
    this.dataOwner,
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
        user: json['user'] as Map<String, dynamic>?,
        expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
        dataOwner: json['dataOwner'] as String?,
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
  final Map<String, dynamic>? user;
  final DateTime? expiresAt;

  /// Whose data is on this device. It can outlive the session.
  final String? dataOwner;

  /// Secrets that are still to be deleted.
  final List<String> staleSecrets;

  static String secretKeyOf(String sessionId, int rev) =>
      'nimvello.auth.secret.$sessionId.$rev';

  static String newSessionId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  String? get secretKey => switch (sessionId) {
    null => null,
    final id => secretKeyOf(id, rev),
  };

  /// Read from the keys of an earlier version and not yet stored as a record:
  /// its secret is still in their token slot.
  bool get isUnmigrated => phase == SessionPhase.active && sessionId == null;

  String encode() => jsonEncode({
    'phase': phase.name,
    'sessionId': sessionId,
    'rev': rev,
    'user': user,
    'expiresAt': expiresAt?.toIso8601String(),
    'dataOwner': dataOwner,
    'staleSecrets': staleSecrets,
  });

  /// This record with the session of [sessionId] in it.
  SessionRecord opened({
    required String sessionId,
    required int rev,
    required Map<String, dynamic> user,
    required DateTime? expiresAt,
    required String? dataOwner,
  }) => SessionRecord(
    phase: SessionPhase.active,
    sessionId: sessionId,
    rev: rev,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    staleSecrets: [
      ...staleSecrets,
      if (secretKey case final key? when key != secretKeyOf(sessionId, rev))
        key,
    ],
  );

  SessionRecord withUser(Map<String, dynamic> user, String? dataOwner) =>
      SessionRecord(
        phase: phase,
        sessionId: sessionId,
        rev: rev,
        user: user,
        expiresAt: expiresAt,
        dataOwner: dataOwner,
        staleSecrets: staleSecrets,
      );

  SessionRecord withStale(List<String> staleSecrets) => SessionRecord(
    phase: phase,
    sessionId: sessionId,
    rev: rev,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    staleSecrets: staleSecrets,
  );

  SessionRecord ending() => SessionRecord(
    phase: SessionPhase.ending,
    sessionId: sessionId,
    rev: rev,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    staleSecrets: staleSecrets,
  );

  /// Without a secret of its own: it is to be deleted.
  SessionRecord retired() => SessionRecord(
    phase: phase,
    user: user,
    expiresAt: expiresAt,
    dataOwner: dataOwner,
    staleSecrets: [...staleSecrets, ?secretKey],
  );

  /// Without a session. [keepOwner] says that the owner's data may still be
  /// there.
  SessionRecord ended({required bool keepOwner}) => SessionRecord(
    dataOwner: keepOwner ? dataOwner : null,
    staleSecrets: retired().staleSecrets,
  );
}
