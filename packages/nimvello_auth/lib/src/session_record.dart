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
    'hasData': hasData,
    'pendingCleanup': pendingCleanup,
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
    hasData: true,
    pendingCleanup: pendingCleanup,
    staleSecrets: [
      ...staleSecrets,
      if (secretKey case final key? when key != secretKeyOf(sessionId, rev))
        key,
    ],
  );

  SessionRecord withUser(Map<String, dynamic> user, String? dataOwner) =>
      _copy(user: user, dataOwner: dataOwner);

  SessionRecord withStale(List<String> staleSecrets) =>
      _copy(staleSecrets: staleSecrets);

  SessionRecord ending() => _copy(phase: SessionPhase.ending);

  SessionRecord _copy({
    SessionPhase? phase,
    Map<String, dynamic>? user,
    String? dataOwner,
    List<String>? staleSecrets,
  }) => SessionRecord(
    phase: phase ?? this.phase,
    sessionId: sessionId,
    rev: rev,
    user: user ?? this.user,
    expiresAt: expiresAt,
    dataOwner: dataOwner ?? this.dataOwner,
    hasData: hasData,
    pendingCleanup: pendingCleanup,
    staleSecrets: staleSecrets ?? this.staleSecrets,
  );

  /// Without a secret of its own: it is to be deleted.
  SessionRecord retired() => SessionRecord(
    phase: phase,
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
      dataOwner: keep ? dataOwner : null,
      hasData: keep,
      pendingCleanup: keep ? pending ?? pendingCleanup : const [],
      staleSecrets: retired().staleSecrets,
    );
  }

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
    return SessionRecord(
      phase: phase,
      sessionId: sessionId,
      rev: rev,
      user: user,
      expiresAt: expiresAt,
      dataOwner: dataOwner,
      hasData: hasData,
      pendingCleanup: left,
      staleSecrets: staleSecrets,
    );
  }
}
