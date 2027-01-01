import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_driver.dart';
import 'auth_user.dart';
import 'logout_handler.dart';
import 'session.dart';
import 'session_record.dart';
import 'session_state.dart';
import 'session_vault.dart';

/// Owns the [Session] and the [SignInAttempt], and is the only writer of what
/// is stored of them.
///
/// Changes run one after another: restore, open, update, end and
/// [SessionHandle.commit]. Calls of the driver for a sign-in and requests don't
/// wait for them. The token of a session is kept in memory.
class SessionMachine {
  SessionMachine({
    required this.driver,
    required this.vault,
    required this.idOf,
    required this.onRefreshed,
    required this.endsOnRejection,
  });

  final AuthDriver driver;
  final SessionVault vault;
  final String? Function(Authenticatable user) idOf;
  final void Function(Authenticatable user) onRefreshed;

  /// Whether a rejected token ends the session.
  final bool Function() endsOnRejection;
  LogoutHandler? logoutHandler;

  /// How long a logout waits for [AuthDriver.signOut] before it ends the local
  /// session.
  static const _signOutTimeout = Duration(seconds: 10);

  final _Queue _queue = _Queue();

  final Rx<Session> _session = Rx<Session>(const SignedOut());
  final Rx<SignInAttempt> _attemptState = Rx<SignInAttempt>(const NoAttempt());
  Session get session => _session.value;
  SignInAttempt get attempt => _attemptState.value;

  // What the session means for apps. Only this class writes them.
  final Rxn<Authenticatable> currentUser = Rxn<Authenticatable>();
  final Rx<SessionState> state = SessionState.guest.obs;
  final Rxn<AuthLink> link = Rxn<AuthLink>();
  final Rxn<SecureStorageException> secureStorageError =
      Rxn<SecureStorageException>();

  _Attempt? _attempt;

  /// The session that is being stored.
  _Handle? _opening;

  /// The logout that was asked for and isn't done yet.
  Future<CleanupResult>? _ending;

  /// Counts the cleanups, so that a late success only changes what the latest
  /// one recorded.
  int _cleanups = 0;

  /// Nothing reported or asked for changes the session anymore.
  bool get isAbandoned => _abandoned;
  bool _abandoned = false;

  _Handle? get _live => switch (_session.value) {
    SignedIn(:final _Handle handle) => handle,
    _ => null,
  };

  /// The open session, or `null` without one and while it ends.
  SessionHandle? get openHandle => (_live?.isOpen ?? false) ? _live : null;

  /// The session whose token is current, also while it ends and until that is
  /// cleared.
  RequestSession? get requestSession => _current;
  String? get secret => _current?.session.secret;

  _Handle? get _current => switch (_session.value) {
    SignedIn(:final _Handle handle) => handle,
    Ending(handle: final _Handle handle) when !handle.cleared => handle,
    _ => null,
  };

  AuthEnd? get endReason => switch (_session.value) {
    SignedOut(:final reason) || Ending(:final reason) => reason,
    SignedIn() => null,
  };

  void _publish([Session? next]) {
    if (next != null) _session.value = next;
    final attempt = _attempt;
    _attemptState.value = switch (attempt?.phase) {
      _ when _opening != null => const Attempting(),
      _Phase.running => const Attempting(),
      _ => switch (attempt?.challenge) {
        null => const NoAttempt(),
        final challenge => Challenged(challenge),
      },
    };
    state.value = switch (_session.value) {
      Ending() => SessionState.loggingOut,
      _ when _attemptState.value is Attempting => SessionState.authenticating,
      SignedIn() => SessionState.authenticated,
      SignedOut() => SessionState.guest,
    };
  }

  /// Restores the stored session. See `AuthService.init`.
  Future<void> restore() => _queue.add(() async {
    try {
      await vault.load();
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      debugPrint('The stored session was not restored. $error');
      return;
    } on StorageException catch (error) {
      debugPrint('The stored session was not restored. $error');
      return;
    }
    _report(await vault.deleteStale());
    switch (vault.record.phase) {
      case SessionPhase.none:
        break;
      case SessionPhase.ending:
        // Its cleanup runs in resume(), once the app has added its hooks,
        // which have to know why it ended.
        _publish(SignedOut(vault.record.endReason));
        _report(await vault.deleteSecrets());
      case SessionPhase.active:
        await _restoreActive(vault.record);
    }
  });

  Future<void> _restoreActive(SessionRecord record) async {
    // Still in the token slot of an earlier version.
    final key = record.secretKey;
    if (record.isUnmigrated || key == null) return;
    final String? secret;
    try {
      secret = await vault.readSecret(key);
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      debugPrint('The stored session was not restored. $error');
      return;
    }
    AuthSession? restored;
    if (record.user case final json?) {
      try {
        restored = await driver.restore(
          AuthSession(
            principal: driver.parsePrincipal(json),
            secret: secret,
            expiresAt: record.expiresAt,
          ),
        );
      } catch (error) {
        debugPrint('The stored session was not restored: $error');
      }
    }
    if (restored != null) {
      currentUser.value = restored.principal;
      _publish(SignedIn(_Handle(this, restored, id: record.sessionId!)));
      return;
    }
    // It is no session anymore, but its user's data is still there.
    try {
      await vault.save(record.ended(unclean: true));
    } on StorageException catch (error) {
      debugPrint('The refused session was not removed: $error');
    }
    _report(await vault.deleteStale());
  }

  void _report(SecureStorageException? failure) {
    if (failure != null) secureStorageError.value = failure;
  }

  /// Lets the driver reconnect the restored session, without waiting for it,
  /// and finishes the cleanup of a session whose end was interrupted.
  void resume() {
    if (vault.record.phase == SessionPhase.ending && _ending == null) {
      unawaited(_finishEnding());
      return;
    }
    final handle = _live;
    if (handle == null || !handle.isOpen || handle.sink != null) return;
    final sink = handle.sink = _Sink(this);
    unawaited(_resume(handle.session, sink));
  }

  Future<void> _finishEnding() => _queue.add(() async {
    if (vault.record.phase != SessionPhase.ending) return;
    try {
      await vault.sync();
      final ending = vault.record;
      if (ending.phase != SessionPhase.ending) return;
      final result = await _clean(ending.pendingCleanup);
      if (await _syncAfterCleanup(ending) case final stored?) {
        await vault.save(_recorded(stored, result));
      }
    } catch (error) {
      // It stays ending, so that the cleanup runs again.
      debugPrint('The interrupted logout was not finished: $error');
    }
  });

  /// Runs the cleanup without navigation.
  Future<CleanupResult> _clean(List<String> pending) async {
    final handler = logoutHandler;
    if (handler == null) return _unrun(pending);
    final run = ++_cleanups;
    try {
      return await _asCleanup(
        () => handler.clean(pending: pending, onRecovered: _recovery(run)),
      );
    } catch (_) {
      // Nothing of this run gets recorded.
      _cleanups++;
      rethrow;
    }
  }

  /// What is stored once the hooks of a cleanup for [ending] are done, which
  /// takes long enough for another writer to have changed it. `null` when it is
  /// about another session by now, which nothing is recorded over.
  Future<SessionRecord?> _syncAfterCleanup(SessionRecord ending) async {
    await vault.sync();
    final stored = vault.record;
    // A record without a session still says whose data is there.
    final another = stored.sessionId == null
        ? stored.hasData && stored.dataOwner != ending.dataOwner
        : stored.sessionId != ending.sessionId;
    return another ? null : stored;
  }

  /// Runs [cleanup] in a zone of its own, which tells a [logout] that one of its
  /// hooks makes from one that the app makes meanwhile.
  Future<T> _asCleanup<T>(Future<T> Function() cleanup) async {
    final run = _CleanupRun();
    try {
      return await runZoned(
        () => Future.sync(cleanup),
        zoneValues: {this: run},
      );
    } finally {
      run.isOver = true;
    }
  }

  /// What a logout gets that is made by a hook of the cleanup that runs, or
  /// `null`. The run waits for the hook, so the answer must not wait for the
  /// run: it says that the cleanup is not done.
  Future<CleanupResult>? get _fromHook => switch (Zone.current[this]) {
    _CleanupRun(isOver: false) => Future.value(
      Pending(vault.record.pendingCleanup),
    ),
    _ => null,
  };

  /// Without a handler there is no hook that could finish a pending cleanup.
  static CleanupResult _unrun(List<String> pending) =>
      pending.isEmpty ? const Clean() : Pending(pending);

  static SessionRecord _recorded(SessionRecord record, CleanupResult result) =>
      switch (result) {
        Clean() => record.ended(unclean: false),
        Pending(:final hooks) => record.ended(unclean: true, pending: hooks),
      };

  void Function(String hook) _recovery(int run) => (hook) {
    unawaited(
      _queue.add(() async {
        if (run != _cleanups || _abandoned) return;
        try {
          await vault.sync();
          await vault.save(vault.record.recovered(hook));
        } on StorageException catch (error) {
          debugPrint('The finished cleanup was not recorded: $error');
        }
      }),
    );
  };

  Future<void> _resume(AuthSession session, _Sink sink) async {
    try {
      await driver.resume(session, sink);
    } catch (error) {
      debugPrint('The session was not resumed: $error');
      sink.link(AuthLink.degraded);
    }
  }

  void _refuseLive() {
    if (_live != null && _ending == null) {
      throw const AlreadySignedInException();
    }
  }

  /// Takes the step [call] of a sign-in. Completes with the session that it
  /// opened, or with none for a challenge.
  Future<(AuthResult, SessionHandle?)> signIn(
    Future<AuthResult> Function(AuthSink sink) call,
  ) async {
    if (_abandoned) throw const AuthCancelledException();
    _refuseLive();
    _cancelAttempt();
    return _run(_Attempt(_Sink(this)), call);
  }

  /// Like [signIn], for the answer to [challenge].
  Future<(AuthResult, SessionHandle?)> answer(
    Object challenge,
    Future<AuthResult> Function(AuthSink sink) call,
  ) async {
    final attempt = _attempt;
    if (attempt == null || !identical(challenge, attempt.challenge)) {
      throw StateError('This challenge is no longer pending. Sign in again.');
    }
    if (attempt.phase != _Phase.waiting) {
      throw StateError('This challenge is already being answered.');
    }
    _refuseLive();
    return _run(attempt, call);
  }

  Future<(AuthResult, SessionHandle?)> _run(
    _Attempt attempt,
    Future<AuthResult> Function(AuthSink sink) call,
  ) async {
    void throwIfCancelled() {
      if (attempt.cancelled) throw const AuthCancelledException();
    }

    _attempt = attempt;
    try {
      attempt.phase = _Phase.queued;
      // A logout that still runs would clear the session this one creates.
      if (_queue.isBusy) {
        await _queue.idle;
        throwIfCancelled();
        _refuseLive();
      }
      attempt.sink.updated = null;
      attempt.phase = _Phase.running;
      _publish();
      final result = await call(attempt.sink);
      switch (result) {
        case AuthChallenged(:final challenge):
          throwIfCancelled();
          attempt
            ..phase = _Phase.waiting
            ..challenge = challenge;
          _publish();
          return (result, null);
        case AuthSuccess(:final session):
          return (result, await _open(attempt, session));
      }
    } catch (_) {
      // A sign-in that took over, or a logout, owns the state by now.
      throwIfCancelled();
      if (identical(_attempt, attempt)) {
        // A challenge waits for another answer.
        if (attempt.challenge == null || attempt.phase == _Phase.storing) {
          _attempt = null;
        } else {
          attempt.phase = _Phase.waiting;
        }
      }
      if (currentUser.value == null) link.value = null;
      _publish();
      rethrow;
    }
  }

  /// Stores the [granted] session and makes it the current one. When it can't
  /// be stored, the sign-in is undone.
  Future<_Handle> _open(_Attempt attempt, AuthSession granted) async {
    final sink = attempt.sink;
    if (attempt.cancelled) {
      // The driver signed in although nobody waits for it anymore.
      await _discard(sink.updated ?? granted);
      throw const AuthCancelledException();
    }
    return _queue.add(() async {
      if (attempt.cancelled || _live != null) {
        await _discard(sink.updated ?? granted);
        if (attempt.cancelled) throw const AuthCancelledException();
        throw const AlreadySignedInException();
      }
      var saved = sink.updated ?? granted;
      var rev = 0;
      String? key;
      final handle = _opening = _Handle(
        this,
        saved,
        id: SessionRecord.newSessionId(),
      )..sink = sink;
      attempt.phase = _Phase.storing;
      var before = vault.record;
      var persisted = false;
      final written = <String>[];
      Future<void> writeSecret() async {
        final next = key = SessionRecord.newSecretKey(handle.id, rev);
        if (saved.secret != null) {
          written.add(next);
          await vault.writeSecret(next, saved.secret);
        }
      }

      try {
        // Nothing may be stored over a record that nobody has seen.
        await vault.sync();
        before = vault.record;
        // Before anything of the previous user is touched.
        await writeSecret();
        if (before.phase == SessionPhase.ending ||
            _isForeign(before, saved.principal)) {
          // A cleanup that is interrupted runs again.
          await vault.save(before.ending(before.endReason));
          final ending = before = vault.record;
          final result = await _clean(ending.pendingCleanup);
          if (await _syncAfterCleanup(ending) case final stored?) {
            before = _recorded(stored, result);
          } else {
            before = vault.record;
            // Somebody else's session was stored while the hooks ran.
            if (before.sessionId != null) {
              throw const AlreadySignedInException();
            }
          }
          // Only their own data may be left for the one who signs in.
          if (_isForeign(before, saved.principal)) {
            await vault.save(before);
            throw CleanupPendingException(before.pendingCleanup);
          }
        }
        await vault.save(_recordOf(before, handle, saved, rev, key!));
        persisted = true;
        // The driver can change the session while it is saved.
        while (sink.updated != null && !identical(sink.updated, saved)) {
          saved = sink.updated!;
          rev++;
          await writeSecret();
          await vault.save(_recordOf(vault.record, handle, saved, rev, key!));
        }
      } catch (error) {
        await _discard(saved);
        if (error is SecureStorageException) secureStorageError.value = error;
        await vault.rollBack(before, written, persisted: persisted);
        _opening = null;
        if (handle.loggedOut) throw const AuthCancelledException();
        rethrow;
      }
      _opening = null;
      if (identical(_attempt, attempt)) _attempt = null;
      handle.session = saved;
      secureStorageError.value = null;
      currentUser.value = saved.principal;
      link.value = sink.lastLink;
      _publish(SignedIn(handle));
      if (sink.ended case final reason?) end(reason).ignore();
      // A secret that stays here is deleted at a later start.
      await vault.deleteStale();
      return handle;
    });
  }

  SessionRecord _recordOf(
    SessionRecord base,
    _Handle handle,
    AuthSession session,
    int rev,
    String secretKey,
  ) => base.opened(
    sessionId: handle.id,
    rev: rev,
    secretKey: secretKey,
    user: session.principal.toJson(),
    expiresAt: session.expiresAt,
    dataOwner: idOf(session.principal),
  );

  /// Whether data is on the device that is or may be another user's than
  /// [next].
  bool _isForeign(SessionRecord record, Authenticatable next) =>
      record.hasData &&
      (record.dataOwner == null || record.dataOwner != idOf(next));

  /// Ends a session that the driver made but that isn't kept.
  Future<void> _discard(AuthSession session) async {
    try {
      await driver.signOut(session, revoke: true).timeout(_signOutTimeout);
    } catch (error) {
      debugPrint('The unused session was not signed out: $error');
    }
  }

  /// Gives up on the sign-in that runs and on the challenge that waits. A
  /// session that is being stored is past that: only a logout ends it.
  void _cancelAttempt() {
    final attempt = _attempt;
    if (attempt == null) return;
    _attempt = null;
    if (attempt.phase == _Phase.storing) return;
    attempt.cancelled = true;
    // The driver never saw an attempt that still waits for its turn.
    if (attempt.phase == _Phase.queued && attempt.challenge == null) return;
    unawaited(
      Future.sync(() => driver.cancel(attempt.sink)).catchError((Object error) {
        debugPrint('The sign-in was not cancelled: $error');
      }),
    );
  }

  void cancelChallenge() {
    if (_attempt?.challenge == null) return;
    _cancelAttempt();
    _publish();
  }

  /// Cancels the sign-in and ends the session, see `AuthService.logout`.
  Future<CleanupResult> logout() {
    if (_fromHook case final running?) return running;
    _cancelAttempt();
    _opening?.loggedOut = true;
    return end(null);
  }

  /// Ends the session. A call while that runs gets the running future, except
  /// one that a hook of it makes, see [_fromHook].
  Future<CleanupResult> end(AuthEnd? reason) {
    if (_fromHook case final running?) return running;
    if (reason == null) {
      _live?.loggedOut = true;
    } else {
      _live?.endedBy ??= reason;
    }
    if (_ending case final running?) return running;
    final done = Completer<CleanupResult>();
    final ending = _ending = done.future;
    _queue
        .add(() => _end(reason))
        .then(
          (result) {
            _ending = null;
            done.complete(result);
          },
          onError: (Object error, StackTrace stackTrace) {
            _ending = null;
            done.completeError(error, stackTrace);
          },
        );
    return ending;
  }

  Future<CleanupResult> _end(AuthEnd? reason) async {
    // The session may have been opened while this waited for its turn.
    final handle = _live;
    if (reason == null) handle?.loggedOut = true;
    link.value = null;
    _publish(Ending(handle, reason));
    var replaced = false;
    try {
      await vault.sync();
      replaced = handle != null && _isReplaced(handle);
      if (!replaced) await vault.save(vault.record.ending(reason));
    } catch (error) {
      // The logout goes on: what it can't record, it can still delete.
      debugPrint('The logout was not recorded: $error');
    }
    if (replaced) return _leave(handle!, reason);
    final ending = vault.record;
    // A session that the server ended can't be revoked.
    Future<void> signOut() async => _signOut(
      handle,
      revoke: reason == null,
      secret: await _latestSecret(handle),
    );
    var cleared = false;
    // Thrown after the cleanup, so that what it came to is recorded.
    (Object, StackTrace)? undeleted;
    Future<void> clear() async {
      cleared = true;
      try {
        await _clear();
      } catch (error, stackTrace) {
        undeleted = (error, stackTrace);
      }
    }

    final pending = vault.record.pendingCleanup;
    CleanupResult? result;
    try {
      if (logoutHandler case final handler?) {
        final run = ++_cleanups;
        result = await _asCleanup<CleanupResult>(
          () => handler.run(
            remoteLogout: signOut,
            clearSession: clear,
            pending: pending,
            onRecovered: _recovery(run),
          ),
        );
      } else {
        try {
          await signOut();
        } catch (_) {
          // Local logout must finish even if the API is offline or the token
          // expired.
        }
        await clear();
        result = _unrun(pending);
      }
    } finally {
      // Nothing of a run that failed gets recorded.
      if (result == null) _cleanups++;
      try {
        // A handler that failed early leaves the credential to delete.
        if (!cleared) await _clear();
        await _recordLogout(ending, result);
        await vault.deleteStale();
      } finally {
        _publish(SignedOut(reason));
      }
    }
    if (undeleted case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return result;
  }

  /// Stores what the cleanup of [ending] came to, or that it failed.
  Future<void> _recordLogout(
    SessionRecord ending,
    CleanupResult? result,
  ) async {
    final stored = await _syncAfterCleanup(ending);
    if (stored == null) return;
    await vault.save(
      result == null ? stored.ended(unclean: true) : _recorded(stored, result),
    );
  }

  /// Whether another writer signed somebody in over [handle]'s stored session.
  bool _isReplaced(_Handle handle) =>
      handle.persisted &&
      vault.record.sessionId != null &&
      vault.record.sessionId != handle.id;

  /// Ends a session that was replaced. The stored record and the data on the
  /// device are the other session's, so no logout hook runs and nothing is
  /// recorded. The app leaves the user's pages and forgets what it holds in
  /// memory all the same.
  Future<CleanupResult> _leave(_Handle handle, AuthEnd? reason) async {
    Future<void> signOut() => _signOut(handle, revoke: reason == null);
    Future<void> forget() async {
      handle.cleared = true;
      link.value = null;
      currentUser.value = null;
    }

    try {
      if (logoutHandler case final handler?) {
        await _asCleanup(
          () => handler.leave(remoteLogout: signOut, clearSession: forget),
        );
      } else {
        await signOut();
      }
    } catch (error) {
      debugPrint('The replaced session was not signed out: $error');
    }
    await forget();
    _report(await vault.deleteStale());
    _publish(SignedOut(reason));
    return const Clean();
  }

  /// The secret to revoke of [handle], whose record is the stored one: another
  /// isolate can have stored a newer one. The handle's own when the store can't
  /// say.
  Future<String?> _latestSecret(_Handle? handle) async {
    if (handle == null) return null;
    final own = handle.session.secret;
    // The record was just read again, so its key is the newest secret's.
    final key = vault.record.secretKey;
    if (vault.record.sessionId != handle.id || key == null) return own;
    try {
      final stored = await vault.readSecret(key).timeout(_signOutTimeout);
      if (stored != null) return stored;
    } catch (error) {
      debugPrint('The stored token could not be read to revoke it: $error');
    }
    return own;
  }

  Future<void> _signOut(
    _Handle? handle, {
    required bool revoke,
    String? secret,
  }) async {
    final user = currentUser.value ?? handle?.user;
    if (user == null) return;
    await driver
        .signOut(
          AuthSession(
            principal: user,
            secret: secret ?? handle?.session.secret,
            expiresAt: handle?.session.expiresAt,
          ),
          revoke: revoke,
        )
        .timeout(_signOutTimeout);
  }

  Future<void> _clear() async {
    // Clear the logical session first so the app is logged out even if the
    // secure-token delete surfaces a keychain/keystore error (which we let
    // propagate rather than swallow).
    link.value = null;
    _current?.cleared = true;
    currentUser.value = null;
    final failure = await vault.deleteSecrets();
    secureStorageError.value = failure;
    if (failure != null) throw failure;
  }

  /// The server refused [secret] for a request of [handle]. Completes with
  /// whether that session is over, before its teardown is done.
  Future<bool> _reject(_Handle handle, String secret) async {
    if (_abandoned) return false;
    // Several requests can fail at once, and a logout may already run.
    if (handle.hasEnded || _ending != null) return true;
    // The request was sent with a secret that was or is being replaced.
    if (handle.replaces(secret)) return false;
    try {
      if (await _takeOverStored(handle)) return false;
    } catch (error) {
      // Whether another isolate replaced it can't be told.
      if (error is SecureStorageException) secureStorageError.value = error;
      return false;
    }
    if (_abandoned) return false;
    if (handle.hasEnded || _ending != null) return true;
    if (handle.replaces(secret) || !endsOnRejection()) return false;
    end(AuthEnd.expired).ignore();
    return true;
  }

  /// Reads the stored session once more: another isolate can have stored a newer
  /// secret for [handle]. Answers whether it has.
  Future<bool> _takeOverStored(_Handle handle) async {
    // Nothing is stored of a session that actAs() opened.
    if (vault.record.sessionId != handle.id) return false;
    final stored = await vault.readStored();
    if (secureStorageError.value?.operation == SecureStorageOperation.read) {
      secureStorageError.value = null;
    }
    if (stored == null) return false;
    final (record, secret) = stored;
    // An older revision is what a failed write of this instance left behind.
    if (secret == null ||
        record.sessionId != handle.id ||
        // Another session may have taken its place while the store was read.
        vault.record.sessionId != handle.id ||
        record.secretKey == vault.record.secretKey ||
        record.rev < vault.record.rev) {
      return false;
    }
    // A change that runs owns the record, and this one may be inside it. The
    // next 401 takes the secret over.
    if (handle.isOpen && !_queue.isBusy) {
      vault.adopt(record);
      handle.session = AuthSession(
        principal: handle.session.principal,
        secret: secret,
        expiresAt: record.expiresAt,
      );
    }
    return true;
  }

  /// Applies a newly loaded [user] to [handle]. `null` when that session is not
  /// open anymore.
  Future<Authenticatable?> refresh(
    SessionHandle handle,
    Authenticatable user,
  ) async {
    if (handle is! _Handle || !handle.isOpen) return null;
    final applied = await _queue.add(() async {
      if (!handle.isOpen) return false;
      handle.session = AuthSession(
        principal: user,
        secret: handle.session.secret,
        expiresAt: handle.session.expiresAt,
      );
      currentUser.value = user;
      try {
        if (await _isStored(handle)) {
          await vault.save(vault.record.withUser(user.toJson(), idOf(user)));
        }
      } on StorageException {
        // The user in memory is the new one all the same.
        if (handle.isOpen) onRefreshed(user);
        rethrow;
      }
      return handle.isOpen;
    });
    if (!applied || !handle.isOpen) return null;
    onRefreshed(user);
    return user;
  }

  /// Throws when a logout took back the sign-in of [handle].
  void throwIfLoggedOut(SessionHandle handle) {
    if (handle is _Handle && handle.loggedOut) {
      throw const AuthCancelledException();
    }
  }

  /// Why the server ended [handle], or `null`.
  AuthEnd? endOf(SessionHandle handle) =>
      handle is _Handle ? handle.endedBy : null;

  /// Makes [user] the signed-in one, without a driver and without storing it.
  void actAs(Authenticatable user, String? secret) {
    _cancelAttempt();
    currentUser.value = user;
    final handle = _Handle(
      this,
      AuthSession(principal: user, secret: secret),
      id: SessionRecord.newSessionId(),
    )..persisted = false;
    _publish(SignedIn(handle));
  }

  /// Leaves this machine behind: cancels its sign-in and ignores what the
  /// driver still reports. Nothing stored changes.
  void abandon() {
    _abandoned = true;
    _opening?.loggedOut = true;
    _live?.loggedOut = true;
    _cancelAttempt();
  }

  /// Whether [sink] belongs to a session that hasn't begun yet.
  bool _isComing(_Sink sink) =>
      identical(_attempt?.sink, sink) || identical(_opening?.sink, sink);

  /// The open session that [sink] reports on.
  _Handle? _openFor(_Sink sink) {
    final live = _live;
    return live != null && identical(live.sink, sink) && live.isOpen
        ? live
        : null;
  }

  void _onLink(_Sink sink, AuthLink value) {
    sink.lastLink = value;
    if (_abandoned) return;
    // Without a session the sign-in that runs is the one to show.
    final signingIn =
        currentUser.value == null &&
        (identical(_opening?.sink, sink) ||
            (identical(_attempt?.sink, sink) &&
                _attempt?.phase == _Phase.running));
    if (signingIn || _openFor(sink) != null) link.value = value;
  }

  Future<void> _onUpdate(_Sink sink, AuthSession session) async {
    if (_abandoned) return;
    if (_isComing(sink)) {
      sink.updated = session;
      return;
    }
    final handle = _openFor(sink);
    if (handle == null) return;
    // Until it is stored, a refused secret of before says nothing.
    if (session.secret != (handle.incoming ?? handle.session).secret) {
      handle.incoming = session;
    }
    final saved = await _queue.add(() async {
      try {
        return handle.isOpen && await _save(handle, session);
      } finally {
        if (identical(handle.incoming, session)) handle.incoming = null;
      }
    });
    if (saved && handle.isOpen) onRefreshed(session.principal);
  }

  /// Applies the [session] that the driver reported to [handle] and stores it.
  /// Answers whether it is the one of the session now.
  Future<bool> _save(_Handle handle, AuthSession session) async {
    try {
      if (!await _isStored(handle)) return false;
    } on StorageException catch (error) {
      // Nothing gets written over a record that can't be read, see save().
      debugPrint('The session record was not read: $error');
    }
    // Requests carry the stored secret until the new one is written. Another
    // user is only taken over with their secret, so that nothing of theirs is
    // sent with the one before it.
    if (idOf(session.principal) == handle.userId) {
      handle.session = AuthSession(
        principal: session.principal,
        secret: handle.session.secret,
        expiresAt: session.expiresAt,
      );
      currentUser.value = session.principal;
    }
    final rev = vault.record.rev + 1;
    final key = SessionRecord.newSecretKey(handle.id, rev);
    try {
      await vault.writeSecret(key, session.secret);
      handle.session = session;
      currentUser.value = session.principal;
      secureStorageError.value = null;
    } catch (error) {
      if (error is SecureStorageException) secureStorageError.value = error;
      // The driver can do nothing about it, and the session goes on with the
      // secret that is stored.
      debugPrint('The updated session was not saved: $error');
      return false;
    }
    try {
      // It may have ended elsewhere while the secret was written.
      if (!await _isStored(handle)) {
        await vault.deleteSecret(key);
        return false;
      }
      await vault.save(_recordOf(vault.record, handle, session, rev, key));
      await vault.deleteStale();
    } on StorageException catch (error) {
      // The new session is used all the same, and the old secret stays for
      // what is stored.
      debugPrint('The updated session was not saved: $error');
    }
    return true;
  }

  /// Whether the stored session is still [handle]'s: another writer can have
  /// ended or replaced it.
  Future<bool> _isStored(_Handle handle) async {
    await vault.sync();
    return vault.record.sessionId == handle.id &&
        vault.record.phase == SessionPhase.active;
  }

  void _onEnd(_Sink sink, AuthEnd reason) {
    if (_abandoned) return;
    if (_isComing(sink)) {
      sink.ended = reason;
      return;
    }
    if (_openFor(sink) != null) end(reason).ignore();
  }
}

/// Marks the zone of the hooks of one cleanup.
class _CleanupRun {
  bool isOver = false;
}

class _Queue {
  Future<void>? _tail;

  bool get isBusy => _tail != null;

  /// Completes when nothing runs or waits.
  Future<void> get idle async {
    while (_tail != null) {
      await _tail;
    }
  }

  /// Runs [task] after those added before it, and at once when there is none.
  Future<T> add<T>(Future<T> Function() task) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      if (previous != null) await previous;
      return await task();
    } finally {
      if (identical(_tail, done.future)) _tail = null;
      done.complete();
    }
  }
}

class _Handle implements SessionHandle, RequestSession {
  _Handle(this._machine, this.session, {required this.id});

  final SessionMachine _machine;
  AuthSession session;

  /// What the driver reports on this session with, once it has one.
  _Sink? sink;

  /// Whether the user asked to end this session, and why the server did. A
  /// sign-in that isn't done yet fails with it.
  bool loggedOut = false;
  AuthEnd? endedBy;

  @override
  final String id;

  /// What the driver reported and isn't stored yet.
  AuthSession? incoming;

  /// Whether it was opened or restored with a stored record, unlike one of
  /// `actAs`.
  bool persisted = true;

  /// Whether [secret] is not, or not for long, the one of this session.
  bool replaces(String secret) => incoming != null || secret != session.secret;

  /// Its logout has deleted the token.
  bool cleared = false;

  @override
  bool get hasEnded => !identical(_machine._current, this);

  @override
  Future<String?> credential() async => hasEnded ? null : session.secret;

  @override
  Future<bool> reject(String credential) => _machine._reject(this, credential);

  @override
  Authenticatable get user => session.principal;

  @override
  String? get userId => _machine.idOf(user);

  @override
  bool get isOpen =>
      identical(_machine._live, this) &&
      _machine._ending == null &&
      !_machine._abandoned;

  @override
  Future<bool> commit(Future<void> Function() write) async {
    if (!isOpen) return false;
    return _machine._queue.add(() async {
      if (!isOpen) return false;
      await write();
      return true;
    });
  }
}

/// How far a sign-in got: waiting for its turn, with the driver, waiting for the
/// answer to a challenge, or being stored.
enum _Phase { queued, running, waiting, storing }

class _Attempt {
  _Attempt(this.sink);

  final _Sink sink;
  _Phase phase = _Phase.queued;
  Object? challenge;

  /// A logout or another sign-in took over.
  bool cancelled = false;
}

class _Sink implements AuthSink {
  _Sink(this._machine);

  final SessionMachine _machine;

  /// What the driver reported before the session began.
  AuthLink? lastLink;
  AuthSession? updated;
  AuthEnd? ended;

  @override
  void link(AuthLink link) => _machine._onLink(this, link);

  @override
  Future<void> update(AuthSession session) => _machine._onUpdate(this, session);

  @override
  void end(AuthEnd reason) => _machine._onEnd(this, reason);
}
