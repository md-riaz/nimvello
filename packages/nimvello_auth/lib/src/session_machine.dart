import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_driver.dart';
import 'auth_user.dart';
import 'logout_handler.dart';
import 'session.dart';
import 'session_state.dart';
import 'session_store.dart';

/// Owns the [Session] and the [SignInAttempt], and is the only writer of what
/// is stored of them.
///
/// Changes run one after another: restore, open, update, end and
/// [SessionHandle.commit]. Calls of the driver for a sign-in and reads of the
/// token for a request don't wait for them.
class SessionMachine {
  SessionMachine({
    required this.driver,
    required this.store,
    required this.idOf,
    required this.onRefreshed,
    this.onUserReplaced,
  });

  final AuthDriver driver;
  final SessionStore store;
  final String? Function(Authenticatable user) idOf;
  final void Function(Authenticatable user) onRefreshed;
  final Future<void> Function()? onUserReplaced;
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
  Future<void>? _ending;

  /// Nothing reported or asked for changes the session anymore.
  bool get isAbandoned => _abandoned;
  bool _abandoned = false;

  _Handle? get _live => switch (_session.value) {
    SignedIn(:final _Handle handle) => handle,
    _ => null,
  };

  /// The open session, or `null` without one and while it ends.
  SessionHandle? get openHandle => (_live?.isOpen ?? false) ? _live : null;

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
    final String? secret;
    try {
      secret = await store.readSecret();
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      debugPrint('The stored session was not restored. $error');
      return;
    }
    final json = store.user();
    AuthSession? restored;
    var broken = false;
    if (json != null) {
      try {
        restored = await driver.restore(
          AuthSession(
            principal: driver.parsePrincipal(json),
            secret: secret,
            expiresAt: store.expiresAt(),
          ),
        );
      } catch (error) {
        debugPrint('The stored session was not restored: $error');
        broken = true;
      }
    }
    if (restored != null) {
      currentUser.value = restored.principal;
      _publish(SignedIn(_Handle(this, restored)));
    } else if (broken || (secret != null && secret.isNotEmpty)) {
      // Without its user this is no session, and its token must not be sent.
      // It happens when a reinstalled iOS app finds it in the keychain.
      try {
        await _clear();
      } catch (error) {
        // A keychain error must not stop the app from starting.
        debugPrint('A token without a user was not deleted: $error');
      }
    }
  });

  /// Lets the driver reconnect the restored session, without waiting for it.
  void resume() {
    final handle = _live;
    if (handle == null || !handle.isOpen || handle.sink != null) return;
    final sink = handle.sink = _Sink(this);
    unawaited(_resume(handle.session, sink));
  }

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
      final handle = _opening = _Handle(this, saved)..sink = sink;
      attempt.phase = _Phase.storing;
      var secretStored = false;
      try {
        if (_isAnotherUsers(saved.principal)) await _replaceStoredUser();
        await store.saveSecret(saved);
        secretStored = true;
        await _saveProfile(saved);
        // The driver can change the session while it is saved.
        while (sink.updated != null && !identical(sink.updated, saved)) {
          saved = sink.updated!;
          await store.saveSecret(saved);
          await _saveProfile(saved);
        }
      } catch (error) {
        await _discard(saved);
        if (error is SecureStorageException) secureStorageError.value = error;
        // When the secure storage refused the first change, whatever is stored
        // is still there: leave it, the token of a locked keyring included.
        if (secretStored || error is! SecureStorageException) {
          try {
            await _clear();
          } catch (error) {
            debugPrint('The unused session was not deleted: $error');
          }
        }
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
      return handle;
    });
  }

  /// Whether a user is stored who may not be [next]. Somebody is still stored
  /// without a session when it couldn't be restored.
  bool _isAnotherUsers(Authenticatable next) {
    final json = store.user();
    if (json == null) return false;
    final String? stored;
    try {
      stored = idOf(driver.parsePrincipal(json));
    } catch (error) {
      debugPrint('The stored user could not be read: $error');
      return true;
    }
    return stored == null || stored != idOf(next);
  }

  /// Ends what is left of the stored user. The token goes first: a locked
  /// storage refuses that, and then nothing has changed. The stored user goes
  /// after the teardown, so that one that was interrupted runs again.
  Future<void> _replaceStoredUser() async {
    await store.deleteSecret();
    await onUserReplaced?.call();
    await store.removeUser();
  }

  /// Ends a session that the driver made but that isn't kept.
  Future<void> _discard(AuthSession session) async {
    try {
      await driver.signOut(session, revoke: true).timeout(_signOutTimeout);
    } catch (error) {
      debugPrint('The unused session was not signed out: $error');
    }
  }

  Future<void> _saveProfile(AuthSession session) async {
    await store.saveUser(session.principal.toJson());
    await store.saveExpiry(session);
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
  Future<void> logout() {
    _cancelAttempt();
    _opening?.loggedOut = true;
    return end(null);
  }

  /// Ends the session. A call while that runs, from a logout hook for example,
  /// gets the running future.
  Future<void> end(AuthEnd? reason) {
    if (reason == null) {
      _live?.loggedOut = true;
    } else {
      _live?.endedBy ??= reason;
    }
    if (_ending case final running?) return running;
    final done = Completer<void>();
    final ending = _ending = done.future;
    _queue
        .add(() => _end(reason))
        .then(
          (_) {
            _ending = null;
            done.complete();
          },
          onError: (Object error, StackTrace stackTrace) {
            _ending = null;
            done.completeError(error, stackTrace);
          },
        );
    return ending;
  }

  Future<void> _end(AuthEnd? reason) async {
    // The session may have been opened while this waited for its turn.
    final handle = _live;
    if (reason == null) handle?.loggedOut = true;
    link.value = null;
    _publish(Ending(handle, reason));
    // A session that the server ended can't be revoked.
    Future<void> signOut() => _signOut(handle, revoke: reason == null);
    try {
      if (logoutHandler case final handler?) {
        await handler.run(remoteLogout: signOut, clearSession: _clear);
      } else {
        try {
          await signOut();
        } catch (_) {
          // Local logout must finish even if the API is offline or the token
          // expired.
        }
        await _clear();
      }
    } finally {
      _publish(SignedOut(reason));
    }
  }

  Future<void> _signOut(_Handle? handle, {required bool revoke}) async {
    final user = currentUser.value ?? handle?.user;
    if (user == null) return;
    String? secret;
    try {
      secret = await store.readSecret();
    } catch (error) {
      // The driver still has to close its connection, and can revoke what the
      // session holds in memory.
      secret = handle?.session.secret;
      debugPrint('The session secret could not be read: $error');
    }
    await driver
        .signOut(
          AuthSession(
            principal: user,
            secret: secret,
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
    currentUser.value = null;
    try {
      await store.removeUser();
    } finally {
      // A preference that stays must not keep the token alive.
      try {
        await store.deleteSecret();
        secureStorageError.value = null;
      } on SecureStorageException catch (error) {
        secureStorageError.value = error;
        rethrow;
      }
    }
  }

  /// Ends the session that was [open] when a request's token was rejected, if
  /// that token is still the current one. Answers whether the session is over.
  bool reject(SessionHandle? open, {required bool current}) {
    // Several requests can fail at once, and a logout may already run.
    if (_ending != null) return true;
    final live = _live;
    if (live == null) return endReason != null;
    if (!identical(open, live) || !current) return false;
    end(AuthEnd.expired).ignore();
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
        await store.saveUser(user.toJson());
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
  void actAs(Authenticatable user) {
    _cancelAttempt();
    currentUser.value = user;
    _publish(SignedIn(_Handle(this, AuthSession(principal: user))));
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
    final saved = await _queue.add(() async {
      if (!handle.isOpen) return false;
      handle.session = session;
      currentUser.value = session.principal;
      try {
        await store.saveSecret(session);
        secureStorageError.value = null;
        // As in refresh(): a preference that can't be written leaves the new
        // user in memory all the same, and keeps nothing else from being
        // written.
        for (final write in [
          () => store.saveUser(session.principal.toJson()),
          () => store.saveExpiry(session),
        ]) {
          try {
            await write();
          } on StorageException catch (error) {
            debugPrint('The updated session was not saved: $error');
          }
        }
      } catch (error) {
        if (error is SecureStorageException) secureStorageError.value = error;
        // The driver can do nothing about it, and the session goes on.
        debugPrint('The updated session was not saved: $error');
        return false;
      }
      return true;
    });
    if (saved && handle.isOpen) onRefreshed(session.principal);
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

class _Handle implements SessionHandle {
  _Handle(this._machine, this.session);

  final SessionMachine _machine;
  AuthSession session;

  /// What the driver reports on this session with, once it has one.
  _Sink? sink;

  /// Whether the user asked to end this session, and why the server did. A
  /// sign-in that isn't done yet fails with it.
  bool loggedOut = false;
  AuthEnd? endedBy;

  @override
  final String id = _newId();

  static String _newId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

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
