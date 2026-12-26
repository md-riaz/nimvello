import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_config.dart';
import 'auth_driver.dart';
import 'auth_status.dart';
import 'auth_user.dart';
import 'logout_handler.dart';
import 'session_state.dart';
import 'token_api_auth_driver.dart';
import 'user_teardown_exception.dart';

/// Owns the session: who is signed in, what is stored of it, and how it ends.
/// How to sign in is the [driver]'s part.
class AuthService extends GetxService {
  static const _userKey = 'velora.auth.user';
  static const _expiresKey = 'velora.auth.expires_at';

  final ApiHttpClient api;
  final StorageService storage;
  final TokenStore tokenStore;
  final AuthConfig config;
  final AuthDriver driver;

  /// Optional hook invoked after a successful login (e.g. to sync feature
  /// entitlements or initialize notifications). A failure here must never
  /// fail login itself — see the try/catch around its invocation below.
  final Future<void> Function(Authenticatable user)? onLoginSuccess;

  /// Ends what the app keeps of a stored user whose session was not restored,
  /// when somebody else signs in: the same teardown as a logout, without the
  /// navigation. Runs before the new session is stored. Completes with what
  /// could not be ended; unless that is empty, the sign-in is refused with a
  /// [UserTeardownException]. `Nimvello.boot()` passes the logout hooks.
  final Future<List<Object>> Function()? onUserReplaced;

  /// Optional hook invoked when [me] or the [driver] brought a new version of
  /// the user. Like [onLoginSuccess] it cannot fail its caller.
  final void Function(Authenticatable user)? onUserRefreshed;
  LogoutHandler? _logoutCoordinator;
  Future<void>? _runningLogout;

  /// How long [logout] waits for [AuthDriver.signOut] before it ends the local
  /// session.
  static const _remoteLogoutTimeout = Duration(seconds: 10);

  AuthService({
    required this.api,
    required this.storage,
    TokenStore? tokenStore,
    required this.config,
    this.onLoginSuccess,
    this.onUserRefreshed,
    this.onUserReplaced,
    AuthDriver? driver,
  }) : tokenStore = tokenStore ?? storage,
       driver = driver ?? TokenApiAuthDriver(api: api, config: config) {
    ever<SessionState>(state, (value) {
      isAuthenticated.value = value == SessionState.authenticated;
    });
    everAll([state, link], (_) {
      status.value = AuthStatus(state.value, link.value);
    });
  }

  final Rxn<Authenticatable> currentUser = Rxn<Authenticatable>();
  final Rx<SessionState> state = SessionState.guest.obs;
  final RxBool isAuthenticated = false.obs;

  /// How the session is connected, or `null` without a session and for a
  /// [driver] that doesn't report it. It never signs the user out.
  final Rxn<AuthLink> link = Rxn<AuthLink>();

  /// [state] and [link] together.
  final Rx<AuthStatus> status = const AuthStatus(SessionState.guest).obs;

  /// The changes of [status].
  Stream<AuthStatus> get statusStream => status.stream;

  AuthUser? get user => userAs<AuthUser>();
  T? userAs<T extends Authenticatable>() {
    final u = currentUser.value;
    return u is T ? u : null;
  }

  /// Identifies [currentUser], or `null` for a guest and for a user without an
  /// id. See [AuthConfig.userIdExtractor].
  String? get userId {
    final user = currentUser.value;
    return user == null ? null : _idOf(user);
  }

  String? _idOf(Authenticatable user) {
    final extract = config.userIdExtractor;
    final json = extract == null ? user.toJson() : const <String, dynamic>{};
    for (final id in [extract?.call(user), json['id'], json['uuid']]) {
      // AuthUser has the id 0 when the server sent none.
      if (id != null && id != 0 && id != '') return id.toString();
    }
    return null;
  }

  /// Whether a user is stored, with a session or without one.
  bool get hasStoredUser => storage.getJson(_userKey) != null;

  /// The id of the stored user, or `null` when there is none or it can't be
  /// told. See [userId].
  String? get storedUserId {
    final json = storage.getJson(_userKey);
    if (json == null) return null;
    try {
      return _idOf(driver.parsePrincipal(json));
    } catch (error) {
      debugPrint('The stored user could not be read: $error');
      return null;
    }
  }

  bool get check => state.value == SessionState.authenticated;
  bool get isLoggingOut => state.value == SessionState.loggingOut;

  void attachLogoutCoordinator(LogoutHandler coordinator) {
    _logoutCoordinator = coordinator;
  }

  /// Whether the server ended the last session, for example because its token
  /// expired. Stays `true` until the next login.
  bool get sessionExpired => _endReason != null;

  /// Why the server ended the last session, or `null`.
  AuthEnd? get endReason => _endReason;
  AuthEnd? _endReason;

  AuthSession? _session;

  /// The sink of the current session, the one of a sign-in that still runs, the
  /// one of a sign-in that waits for an answer, and the one of a session that is
  /// being stored.
  _Sink? _sink;
  _Sink? _pendingSink;
  _Sink? _challengeSink;
  _Sink? _openingSink;

  /// The challenge that [answer] takes.
  Object? _challenge;

  /// Completes when the session that is being stored is done.
  Future<void>? _opening;

  /// Goes up with every sign-in, logout and [abandon]. A sign-in that isn't the
  /// latest one anymore is cancelled.
  int _attempt = 0;

  /// Goes up with every [logout] and [abandon].
  int _logouts = 0;

  bool _abandoned = false;

  /// Counts the sessions that started or ended, so a late answer can't end or
  /// revive the wrong one.
  int _sessions = 0;

  /// The token last read from or written to the store: what a failed write puts
  /// back. The session's own secret may never have been stored.
  String? _storedToken;

  /// The last failure of the secure storage while it handled the session, or
  /// `null`. It is set when the stored token could not be read, and when a
  /// session could not be stored or deleted, and cleared the next time that
  /// works.
  final Rxn<SecureStorageException> secureStorageError =
      Rxn<SecureStorageException>();

  /// Restores the stored session. Quick, and without the network: call
  /// [start] to let the [driver] reconnect.
  ///
  /// When the secure storage can't be read, the app starts signed out, with
  /// [secureStorageError] set and everything stored left as it is, so that a
  /// later start can restore the session.
  Future<AuthService> init() async {
    if (driver.http?.endSessionOnUnauthorized ?? false) {
      api.onUnauthorized = _onUnauthorized;
    }
    final String? secret;
    try {
      secret = _storedToken = await tokenStore.getToken();
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      debugPrint('The stored session was not restored. $error');
      state.value = SessionState.guest;
      return this;
    }
    final json = storage.getJson(_userKey);
    AuthSession? session;
    var broken = false;
    if (json != null) {
      try {
        session = await driver.restore(
          AuthSession(
            principal: driver.parsePrincipal(json),
            secret: secret,
            expiresAt: DateTime.tryParse(
              storage.get<String>(_expiresKey) ?? '',
            ),
          ),
        );
      } catch (error) {
        debugPrint('The stored session was not restored: $error');
        broken = true;
      }
    }
    if (session != null) {
      _session = session;
      currentUser.value = session.principal;
      state.value = SessionState.authenticated;
    } else {
      // Without its user this is no session, and its token must not be sent.
      // It happens when a reinstalled iOS app finds it in the keychain.
      if (broken || (secret != null && secret.isNotEmpty)) {
        try {
          await _clearLocalSession();
        } catch (error) {
          // A keychain error must not stop the app from starting.
          debugPrint('A token without a user was not deleted: $error');
        }
      }
      state.value = SessionState.guest;
    }
    return this;
  }

  /// Lets the [driver] reconnect the restored session, without waiting for it.
  /// `Nimvello.boot()` calls this once the logout hooks are in place.
  void start() {
    final session = _session;
    if (_abandoned || session == null || !check || _sink != null) return;
    final sink = _sink = _Sink(this);
    unawaited(_resume(session, sink));
  }

  Future<void> _resume(AuthSession session, _Sink sink) async {
    try {
      await driver.resume(session, sink);
    } catch (error) {
      debugPrint('The session was not resumed: $error');
      sink.link(AuthLink.degraded);
    }
  }

  /// Signs in and returns the user. Throws an [AuthChallengeException] when the
  /// [driver] asks for another step; use [signIn] to handle that.
  Future<Authenticatable> login(Object credentials) async =>
      switch (await signIn(credentials)) {
        AuthSuccess(:final session) => session.principal,
        AuthChallenged(:final challenge) => throw AuthChallengeException(
          challenge,
        ),
      };

  /// Whether a sign-in waits for the [driver], or its session is being stored.
  bool get isSigningIn => _pendingSink != null || _openingSink != null;

  /// Signs in with [credentials], whose type the [driver] defines. It takes the
  /// place of a sign-in that still runs and of an unanswered challenge.
  ///
  /// Throws an [AuthCancelledException] when a [logout] or another sign-in takes
  /// its place in turn.
  Future<AuthResult> signIn(Object credentials) =>
      _signIn((sink) => driver.signIn(credentials, sink));

  /// Answers the [challenge] of [signIn]. Throws a [StateError] when that
  /// challenge isn't the one that is waiting anymore.
  Future<AuthResult> answer(Object challenge, Object answer) async {
    final sink = _challengeSink;
    if (sink == null || !identical(challenge, _challenge)) {
      throw StateError('This challenge is no longer pending. Sign in again.');
    }
    if (identical(_pendingSink, sink)) {
      throw StateError('This challenge is already being answered.');
    }
    return _signIn(
      (sink) => driver.answer(challenge, answer, sink),
      sink: sink,
    );
  }

  /// Gives up on the challenge that waits for an answer, and on an answer that
  /// still runs.
  void cancelChallenge() {
    if (_challengeSink == null) return;
    _cancelAttempts();
    state.value = _idleState;
  }

  /// Cancels the running sign-in and the pending challenge, except [keep].
  void _cancelAttempts({_Sink? keep}) {
    _attempt++;
    final cancelled = {?_pendingSink, ?_challengeSink}
      ..remove(keep)
      // It is past the driver: a logout revokes its session.
      ..remove(_openingSink);
    _pendingSink = null;
    if (keep == null) {
      _challengeSink = null;
      _challenge = null;
    }
    for (final sink in cancelled) {
      unawaited(
        Future.sync(() => driver.cancel(sink)).catchError((Object error) {
          debugPrint('The sign-in was not cancelled: $error');
        }),
      );
    }
  }

  Future<AuthResult> _signIn(
    Future<AuthResult> Function(AuthSink sink) attempt, {
    _Sink? sink,
  }) async {
    _cancelAttempts(keep: sink);
    final generation = _attempt;
    final logouts = _logouts;
    void throwIfCancelled() {
      if (generation != _attempt) throw const AuthCancelledException();
    }

    // A logout that still runs would clear the session this login creates.
    await _waitForSession();
    throwIfCancelled();
    final pending = _pendingSink = sink ?? _Sink(this);
    pending.updated = null;
    state.value = SessionState.authenticating;
    final AuthResult result;
    try {
      result = await attempt(pending);
      // Another session may be on its way out, or being stored.
      await _waitForSession();
      if (generation != _attempt) {
        // The driver signed in although nobody waits for it anymore.
        if (result case AuthSuccess(:final session)) {
          await _discard(pending.updated ?? session);
        }
        throw const AuthCancelledException();
      }
      if (result case AuthSuccess(:final session)) {
        final opened = Completer<void>();
        _opening = opened.future;
        _openingSink = pending;
        _pendingSink = null;
        try {
          await _open(pending.updated ?? session, pending);
        } finally {
          if (identical(_openingSink, pending)) _openingSink = null;
          if (identical(_opening, opened.future)) _opening = null;
          opened.complete();
        }
      }
    } catch (_) {
      // A sign-in that took over, or a logout, owns the state by now.
      throwIfCancelled();
      if (identical(_pendingSink, pending)) _pendingSink = null;
      if (currentUser.value == null) link.value = null;
      state.value = _idleState;
      rethrow;
    }
    if (result case AuthChallenged(:final challenge)) {
      _pendingSink = null;
      _challengeSink = pending;
      _challenge = challenge;
      state.value = _idleState;
      return result;
    }
    if (logouts != _logouts) throw const AuthCancelledException();
    final user = currentUser.value;
    if (user != null) {
      try {
        await onLoginSuccess?.call(user);
      } catch (_) {
        // A post-login hook failure (features/notifications) must not fail
        // login.
      }
    }
    if (logouts != _logouts) throw const AuthCancelledException();
    if (_endReason case final reason?) {
      // The server refused the new session while the hook ran.
      if (driver.http == null) throw AuthSessionEndedException(reason);
      throw const ApiException(
        message: 'The session ended right after the login.',
        statusCode: 401,
        sessionEnded: true,
      );
    }
    return result;
  }

  /// Waits until no logout runs and no session is being stored.
  Future<void> _waitForSession() async {
    while (true) {
      final running = _runningLogout ?? _opening;
      if (running == null) return;
      try {
        await running;
      } catch (_) {
        // The caller of logout gets the error.
      }
    }
  }

  SessionState get _idleState => currentUser.value == null
      ? SessionState.guest
      : SessionState.authenticated;

  /// Saves [session] and makes it the current one, reported on by [sink]. When
  /// it can't be saved, the sign-in is undone.
  Future<void> _open(AuthSession session, _Sink sink) async {
    final previous = currentUser.value == null ? null : _session;
    String? previousSecret;
    if (previous != null) {
      try {
        previousSecret = await tokenStore.getToken();
      } catch (_) {
        previousSecret = previous.secret;
      }
    }
    final previousSink = _sink;
    // Late reports and answers of the last session must not mix in.
    _sink = null;
    _sessions++;
    var saved = session;
    var secretStored = false;
    var secretLost = false;
    try {
      if (previous == null && _isAnotherUsers(saved.principal)) {
        await _replaceStoredUser();
      }
      await _saveSecret(
        saved,
        // No logout runs while a sign-in is stored, so this read is safe.
        before: previous != null ? previousSecret : await _storedSecret(),
        onLost: () => secretLost = true,
      );
      secretStored = true;
      await _saveProfile(saved);
      // The driver can change the session while it is saved.
      while (sink.updated != null && !identical(sink.updated, saved)) {
        final before = saved.secret;
        await _save(saved = sink.updated!, before: before);
      }
    } catch (error) {
      await _discard(saved);
      if (error is SecureStorageException) secureStorageError.value = error;
      // When the secure storage refused the first change, whatever is stored is
      // still there: leave it, the token of a locked keyring included. A user
      // whose teardown failed stays stored too, so that it runs again.
      final untouched =
          error is UserTeardownException ||
          (!secretStored && error is SecureStorageException);
      try {
        if (previous == null) {
          if (!untouched) await _clearLocalSession();
        } else {
          if (!untouched) {
            final restored = AuthSession(
              principal: currentUser.value ?? previous.principal,
              secret: previousSecret,
              expiresAt: previous.expiresAt,
            );
            // Not `_save`: the token in the store is the refused one, which
            // must not be put back when this write fails.
            previousSecret == null
                ? await tokenStore.clearToken()
                : await tokenStore.setToken(previousSecret);
            _storedToken = previousSecret;
            await _saveProfile(restored);
          }
          if (secretLost) {
            // The session can't go on without its token.
            _expireUnlessEnding();
          } else if (previousSink != null &&
              _runningLogout == null &&
              !_abandoned) {
            // Ending the new session may have closed the connection.
            unawaited(_resume(previous, _sink = _Sink(this)));
          }
        }
      } catch (error) {
        debugPrint('The last session could not be restored: $error');
        // It waits for this sign-in to be done, then signs out.
        if (previous != null) _expireUnlessEnding();
      }
      rethrow;
    }
    // Stored: from here a logout or an end has nothing to wait for.
    _openingSink = null;
    _opening = null;
    _session = saved;
    _sink = sink;
    secureStorageError.value = null;
    currentUser.value = saved.principal;
    _endReason = null;
    _sessions++;
    link.value = sink.lastLink;
    state.value = SessionState.authenticated;
    if (sink.ended case final reason?) _onEnd(sink, reason);
  }

  /// A logout that is already waiting stays a logout, not an expiry.
  void _expireUnlessEnding() {
    if (_runningLogout == null) _endSession(AuthEnd.expired).ignore();
  }

  /// Whether a user is stored who may not be [next]. Somebody is still stored
  /// without a session when it couldn't be restored.
  bool _isAnotherUsers(Authenticatable next) {
    if (!hasStoredUser) return false;
    final stored = storedUserId;
    return stored == null || stored != _idOf(next);
  }

  /// Ends what is left of the stored user. The token goes first: a locked
  /// storage refuses that, and then nothing has changed. The stored user goes
  /// after the teardown, so that one that failed or was interrupted runs again.
  Future<void> _replaceStoredUser() async {
    await tokenStore.clearToken();
    List<Object> failures;
    try {
      failures = await onUserReplaced?.call() ?? const [];
    } catch (error) {
      failures = [error];
    }
    if (failures.isNotEmpty) throw UserTeardownException(failures);
    await storage.remove(_userKey);
    await storage.remove(_expiresKey);
  }

  /// Ends a session that the [driver] made but that isn't kept.
  Future<void> _discard(AuthSession session) async {
    try {
      await driver.signOut(session, revoke: true).timeout(_remoteLogoutTimeout);
    } catch (error) {
      debugPrint('The unused session was not signed out: $error');
    }
  }

  Future<String?> _storedSecret() async {
    try {
      return await tokenStore.getToken();
    } catch (_) {
      return null; // Nothing to put back.
    }
  }

  Future<void> _save(AuthSession session, {required String? before}) async {
    await _saveSecret(session, before: before);
    await _saveProfile(session);
  }

  /// A write that fails can have deleted the token before it, as the Keychain
  /// plugin does, so [before], the token that was there, is put back unless the
  /// write is [stale] by then. [onLost] is called when that fails.
  ///
  /// Nothing is awaited ahead of the write: a logout that starts meanwhile would
  /// clear the store first.
  Future<void> _saveSecret(
    AuthSession session, {
    required String? before,
    bool Function()? stale,
    void Function()? onLost,
  }) async {
    final secret = session.secret;
    if (secret == null) {
      await tokenStore.clearToken();
      _storedToken = null;
      return;
    }
    try {
      await tokenStore.setToken(secret);
      _storedToken = secret;
    } on SecureStorageException {
      if (before != null &&
          !(stale?.call() ?? false) &&
          !await _putBack(before)) {
        onLost?.call();
      }
      rethrow;
    }
  }

  /// Whether [secret] is stored again, or nothing tells that it isn't.
  Future<bool> _putBack(String secret) async {
    try {
      if (await tokenStore.getToken() == secret) return true;
    } catch (_) {
      // A locked store changes nothing, and its requests fail until unlocked.
      return true;
    }
    try {
      await tokenStore.setToken(secret);
      return true;
    } catch (error) {
      debugPrint('The token of the session was lost: $error');
      return false;
    }
  }

  Future<void> _saveProfile(AuthSession session) async {
    await storage.setJson(_userKey, session.principal.toJson());
    await _saveExpiry(session);
  }

  Future<void> _saveExpiry(AuthSession session) async {
    if (session.expiresAt case final expiresAt?) {
      await storage.set(_expiresKey, expiresAt.toIso8601String());
    } else {
      await storage.remove(_expiresKey);
    }
  }

  bool _isCurrent(_Sink sink) =>
      !_abandoned &&
      identical(_sink, sink) &&
      _runningLogout == null &&
      !isLoggingOut;

  /// Whether [sink] belongs to a session that hasn't begun yet.
  bool _isComing(_Sink sink) =>
      identical(_pendingSink, sink) ||
      identical(_challengeSink, sink) ||
      identical(_openingSink, sink);

  void _onLink(_Sink sink, AuthLink value) {
    sink.lastLink = value;
    // Without a session the sign-in that runs is the one to show.
    final signingIn =
        (identical(_pendingSink, sink) || identical(_openingSink, sink)) &&
        currentUser.value == null;
    if (_isCurrent(sink) || signingIn) link.value = value;
  }

  Future<void> _onUpdate(_Sink sink, AuthSession session) async {
    if (_isComing(sink)) {
      sink.updated = session;
      return;
    }
    if (!_isCurrent(sink)) return;
    final generation = _sessions;
    // Checked before each write: a logout that starts meanwhile clears after it.
    bool stale() => generation != _sessions || !_isCurrent(sink);
    final before = _storedToken;
    _session = session;
    currentUser.value = session.principal;
    var secretLost = false;
    try {
      await _saveSecret(
        session,
        before: before,
        stale: stale,
        onLost: () => secretLost = true,
      );
      if (stale()) return;
      await storage.setJson(_userKey, session.principal.toJson());
      if (stale()) return;
      await _saveExpiry(session);
      if (stale()) return;
      secureStorageError.value = null;
    } catch (error) {
      if (error is SecureStorageException) secureStorageError.value = error;
      // The driver can do nothing about it, and the session goes on unless it
      // lost its token.
      debugPrint('The updated session was not saved: $error');
      if (secretLost && !stale()) _endSession(AuthEnd.expired).ignore();
      return;
    }
    _refreshed(session.principal);
  }

  void _onEnd(_Sink sink, AuthEnd reason) {
    if (_isComing(sink)) {
      sink.ended = reason;
      return;
    }
    // Another sign-in that runs doesn't keep this session.
    if (!_isCurrent(sink) || currentUser.value == null) return;
    _endSession(reason).ignore();
  }

  void _refreshed(Authenticatable user) {
    try {
      onUserRefreshed?.call(user);
    } catch (error) {
      debugPrint('The refreshed user was not applied: $error');
    }
  }

  /// Ends the session, and cancels a sign-in that runs or waits for an answer.
  Future<void> logout() {
    _logouts++;
    _cancelAttempts();
    return _runningLogout ?? _endSession(null);
  }

  /// Leaves this service behind: cancels its sign-ins and ignores what the
  /// [driver] still reports. Nothing stored changes. `Nimvello.reset()` calls
  /// this.
  void abandon() {
    _abandoned = true;
    _logouts++;
    _cancelAttempts();
    _sink = null;
    _sessions++;
    if (api.onUnauthorized == _onUnauthorized) api.onUnauthorized = null;
  }

  /// Ends the session whose [token] the server rejected.
  /// Completes with whether that session is over, before its teardown is done.
  Future<bool> _onUnauthorized(String token) async {
    if (_abandoned) return false;
    final session = _sessions;
    final String? current;
    try {
      current = await _readToken();
    } catch (_) {
      return false;
    }
    // Several requests can fail at once, and a logout may already run.
    if (_runningLogout != null) return true;
    if (currentUser.value == null || isLoggingOut) return sessionExpired;
    // A new session is taking this one's place.
    if (_openingSink != null) return false;
    // The token of an earlier session, or one that was refreshed since.
    if (session != _sessions || current != token) return false;
    _endSession(AuthEnd.expired).ignore();
    return true;
  }

  Future<void> _endSession(AuthEnd? reason) {
    // A session that is being stored is ended once it is complete.
    final opening = _opening;
    final ending = opening == null
        ? _teardown(reason)
        : opening.then((_) => _teardown(reason));
    return _runningLogout = ending.whenComplete(() => _runningLogout = null);
  }

  Future<void> _teardown(AuthEnd? reason) {
    _endReason = reason;
    link.value = null;
    // A session that the server ended can't be revoked.
    Future<void> signOut() => _signOut(revoke: reason == null);
    return _startLogout(signOut);
  }

  Future<void> _startLogout(Future<void> Function() remoteLogout) {
    final coordinator = _logoutCoordinator;
    if (coordinator == null) {
      return _logoutWithoutCoordinator(remoteLogout);
    }

    return coordinator.run(
      remoteLogout: remoteLogout,
      clearSession: _clearLocalSession,
    );
  }

  Future<void> _logoutWithoutCoordinator(
    Future<void> Function() remoteLogout,
  ) async {
    state.value = SessionState.loggingOut;
    try {
      try {
        await remoteLogout();
      } catch (_) {
        // Local logout must finish even if the API is offline or token expired.
      }
      await _clearLocalSession();
    } finally {
      state.value = SessionState.guest;
    }
  }

  Future<void> _signOut({required bool revoke}) async {
    final user = currentUser.value ?? _session?.principal;
    if (user == null) return;
    String? secret;
    try {
      secret = await tokenStore.getToken();
    } catch (error) {
      // The driver still has to close its connection, and can revoke what the
      // session holds in memory.
      secret = _session?.secret;
      debugPrint('The session secret could not be read: $error');
    }
    await driver
        .signOut(
          AuthSession(
            principal: user,
            secret: secret,
            expiresAt: _session?.expiresAt,
          ),
          revoke: revoke,
        )
        .timeout(_remoteLogoutTimeout);
  }

  Future<void> _clearLocalSession() async {
    // Clear the logical session first so the app is logged out even if the
    // secure-token delete surfaces a keychain/keystore error (which we let
    // propagate rather than swallow).
    _sessions++;
    _session = null;
    _sink = null;
    link.value = null;
    currentUser.value = null;
    await storage.remove(_userKey);
    await storage.remove(_expiresKey);
    try {
      await tokenStore.clearToken();
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      rethrow;
    }
    secureStorageError.value = null;
  }

  /// Loads the signed-in user anew. Returns `null`, and changes nothing, when
  /// the session ended or another one started while the server answered, or
  /// when the [driver] has nothing to load.
  Future<Authenticatable?> me() async {
    final session = _sessions;
    final user = await driver.fetchPrincipal();
    if (user == null ||
        session != _sessions ||
        _runningLogout != null ||
        _openingSink != null ||
        isLoggingOut) {
      return null;
    }

    currentUser.value = user;
    if (_session case final current?) {
      _session = AuthSession(
        principal: user,
        secret: current.secret,
        expiresAt: current.expiresAt,
      );
    }
    state.value = SessionState.authenticated;
    await storage.setJson(_userKey, user.toJson());
    // Logout or another sign-in may have happened during the write.
    if (session != _sessions || _runningLogout != null || isLoggingOut) {
      return null;
    }
    _refreshed(user);
    return user;
  }

  /// The [AuthSession.secret] of the current session. An [ApiHttpClient] reads
  /// its bearer token with this.
  ///
  /// `null` without a session, and then the storage is not read: a token that
  /// is stored all the same is nobody's. Throws a [SecureStorageException], and
  /// sets [secureStorageError], when it can't be read.
  Future<String?> token() async =>
      currentUser.value == null ? null : _readToken();

  Future<String?> _readToken() async {
    try {
      final token = await tokenStore.getToken();
      if (secureStorageError.value?.operation == SecureStorageOperation.read) {
        secureStorageError.value = null;
      }
      return token;
    } on SecureStorageException catch (error) {
      secureStorageError.value = error;
      rethrow;
    }
  }
}

class _Sink implements AuthSink {
  _Sink(this._auth);

  final AuthService _auth;

  /// What the driver reported before the session began.
  AuthLink? lastLink;
  AuthSession? updated;
  AuthEnd? ended;

  @override
  void link(AuthLink link) => _auth._onLink(this, link);

  @override
  Future<void> update(AuthSession session) => _auth._onUpdate(this, session);

  @override
  void end(AuthEnd reason) => _auth._onEnd(this, reason);
}
