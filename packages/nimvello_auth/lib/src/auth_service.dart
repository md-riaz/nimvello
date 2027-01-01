import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_config.dart';
import 'auth_driver.dart';
import 'auth_status.dart';
import 'auth_user.dart';
import 'legacy_session.dart';
import 'logout_handler.dart';
import 'platform_record_store.dart'
    if (dart.library.io) 'platform_record_store_io.dart';
import 'session.dart';
import 'session_machine.dart';
import 'session_state.dart';
import 'session_stores.dart';
import 'session_vault.dart';
import 'token_api_auth_driver.dart';

/// Owns the session: who is signed in, what is stored of it, and how it ends.
/// How to sign in is the [driver]'s part.
class AuthService extends GetxService {
  final ApiClient api;
  final NimvelloStorage storage;
  final AuthConfig config;
  final AuthDriver driver;

  /// Optional hook invoked after a successful login (e.g. to sync feature
  /// entitlements or initialize notifications). A failure here must never
  /// fail login itself — see the try/catch around its invocation below.
  final Future<void> Function(Authenticatable user)? onLoginSuccess;

  /// Optional hook invoked when [me] or the [driver] brought a new version of
  /// the user. Like [onLoginSuccess] it cannot fail its caller.
  final void Function(Authenticatable user)? onUserRefreshed;

  /// Whether a rejected token may end the session yet. `Nimvello.boot()`
  /// answers `false` until its logout hooks are in place.
  final bool Function() canEndSession;

  late final SessionVault _vault;
  late final SessionMachine _machine;

  AuthService({
    required this.api,
    required this.storage,
    SessionSecretStore? secretStore,
    SessionRecordStore? recordStore,
    required this.config,
    this.onLoginSuccess,
    this.onUserRefreshed,
    AuthDriver? driver,
    this.canEndSession = _always,
  }) : driver = driver ?? TokenApiAuthDriver(api: api, config: config) {
    _vault = SessionVault(
      records: recordStore ?? platformRecordStore(storage),
      secrets: secretStore ?? StorageSecretStore(storage),
      // A custom store of earlier versions also holds their token.
      legacy: LegacySession(
        storage: storage,
        tokens: switch (secretStore) {
          final TokenStore tokens => tokens,
          _ => storage,
        },
      ),
      ownerOf: _ownerOf,
      reload: storage.reload,
    );
    _machine = SessionMachine(
      driver: this.driver,
      vault: _vault,
      idOf: _idOf,
      onRefreshed: _refreshed,
      endsOnRejection: () =>
          (this.driver.http?.endSessionOnUnauthorized ?? false) &&
          canEndSession(),
    );
    ever<SessionState>(state, (value) {
      isAuthenticated.value = value == SessionState.authenticated;
    });
    everAll([state, link], (_) {
      status.value = AuthStatus(state.value, link.value);
    });
  }

  static bool _always() => true;

  /// Who is signed in, and the session of that. It can be read in an `Obx`.
  Session get session => _machine.session;

  /// The sign-in that is under way. It can be read in an `Obx`.
  SignInAttempt get attempt => _machine.attempt;

  /// The user of [session]. Read it only: the service writes it.
  Rxn<Authenticatable> get currentUser => _machine.currentUser;

  /// [session] and [attempt] in one value. Read it only: the service writes it.
  Rx<SessionState> get state => _machine.state;
  final RxBool isAuthenticated = false.obs;

  /// How the session is connected, or `null` without a session and for a
  /// [driver] that doesn't report it. It never signs the user out.
  Rxn<AuthLink> get link => _machine.link;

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

  /// Whether a user's session or data is stored. Known once [init] has run.
  @Deprecated('Will be removed with the outbox of nimvello_offline (WP 4.2).')
  bool get hasStoredUser => _vault.record.hasData;

  /// The id of that user, or `null` when there is none or it can't be told. See
  /// [userId].
  @Deprecated('Will be removed with the outbox of nimvello_offline (WP 4.2).')
  String? get storedUserId => _vault.record.dataOwner;

  String? _ownerOf(Map<String, dynamic> json) {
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
    _machine.logoutHandler = coordinator;
  }

  /// Whether the server ended the last session, for example because its token
  /// expired. Stays `true` until the next login.
  bool get sessionExpired => endReason != null;

  /// Why the server ended the last session, or `null`.
  AuthEnd? get endReason => _machine.endReason;

  /// The last failure of the secure storage while it handled the session, or
  /// `null`. It is set when the stored token could not be read, and when a
  /// session could not be stored or deleted, and cleared the next time that
  /// works.
  Rxn<SecureStorageException> get secureStorageError =>
      _machine.secureStorageError;

  /// Restores the stored session. Quick, and without the network: call
  /// [start] to let the [driver] reconnect.
  ///
  /// When the secure storage can't be read, the app starts signed out, with
  /// [secureStorageError] set and everything stored left as it is, so that a
  /// later start can restore the session.
  Future<AuthService> init() async {
    await _machine.restore();
    return this;
  }

  /// Lets the [driver] reconnect the restored session, without waiting for it.
  /// `Nimvello.boot()` calls this once the logout hooks are in place.
  void start() => _machine.resume();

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
  bool get isSigningIn => attempt is Attempting;

  /// Signs in with [credentials], whose type the [driver] defines. It takes the
  /// place of a sign-in that still runs and of an unanswered challenge. While a
  /// logout runs it waits for it.
  ///
  /// Throws an [AlreadySignedInException] while somebody is signed in, an
  /// [AuthCancelledException] when a [logout] or another sign-in takes its
  /// place, and a [CleanupPendingException] when another user's data could not
  /// be cleared.
  Future<AuthResult> signIn(Object credentials) async => _finishSignIn(
    await _machine.signIn((sink) => driver.signIn(credentials, sink)),
  );

  /// Answers the [challenge] of [signIn]. Throws a [StateError] when that
  /// challenge isn't the one that is waiting anymore.
  Future<AuthResult> answer(Object challenge, Object answer) async =>
      _finishSignIn(
        await _machine.answer(
          challenge,
          (sink) => driver.answer(challenge, answer, sink),
        ),
      );

  /// Gives up on the challenge that waits for an answer, and on an answer that
  /// still runs.
  void cancelChallenge() => _machine.cancelChallenge();

  Future<AuthResult> _finishSignIn(
    (AuthResult, SessionHandle?) signedIn,
  ) async {
    final (result, handle) = signedIn;
    if (handle == null) return result;
    _machine.throwIfLoggedOut(handle);
    if (currentUser.value case final user?) {
      try {
        await onLoginSuccess?.call(user);
      } catch (_) {
        // A post-login hook failure (features/notifications) must not fail
        // login.
      }
    }
    _machine.throwIfLoggedOut(handle);
    if (_machine.endOf(handle) case final reason?) {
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

  void _refreshed(Authenticatable user) {
    try {
      onUserRefreshed?.call(user);
    } catch (error) {
      debugPrint('The refreshed user was not applied: $error');
    }
  }

  /// Ends the session, and cancels a sign-in that runs or waits for an answer.
  ///
  /// The credential is deleted and the app is signed out whatever the cleanup
  /// comes to. The result says whether the logout hooks cleared the user's data;
  /// what is [Pending] is recorded, and has to finish before somebody else can
  /// sign in.
  Future<CleanupResult> logout() => _machine.logout();

  /// Leaves this service behind: cancels its sign-ins and ignores what the
  /// [driver] still reports. Nothing stored changes. `Nimvello.reset()` calls
  /// this.
  void abandon() => _machine.abandon();

  /// Signs [user] in without the [driver] and stores nothing. Only for tests:
  /// `Nimvello.actingAs` calls it. Throws a [StateError] outside GetX test mode.
  void actAs(Authenticatable user, {String? token}) {
    if (!Get.testMode) throw StateError('actAs() is only for tests.');
    _machine.actAs(user, token);
  }

  /// Loads the signed-in user anew. Returns `null`, and changes nothing, when
  /// the session ended or another one started while the server answered, or
  /// when the [driver] has nothing to load.
  Future<Authenticatable?> me() async {
    final open = _machine.openHandle;
    final user = await driver.fetchPrincipal();
    if (user == null || open == null) return null;
    return _machine.refresh(open, user);
  }

  /// The [AuthSession.secret] of the current session, or `null` without one. It
  /// is kept in memory. One that another isolate stored is taken over after the
  /// server rejected this one.
  Future<String?> token() async => _machine.secret;

  /// What an [ApiHttpClient] takes as `session:`, so that its requests carry the
  /// token of the session they are made in. `null` without a session, and for a
  /// [driver] without HTTP, which keeps its secret away from requests.
  RequestSession? requestSession() =>
      driver.http == null ? null : _machine.requestSession;

  /// The secret of the stored session, for code without an [AuthService], such
  /// as a background isolate. `null` when no session is stored. It changes
  /// nothing, and doesn't read what an earlier version stored.
  ///
  /// Pass the stores that the app's service was given.
  static Future<String?> storedSecret(
    NimvelloStorage storage, {
    SessionSecretStore? secretStore,
    SessionRecordStore? recordStore,
  }) async {
    final stored = await readStoredSession(
      reload: storage.reload,
      records: recordStore ?? platformRecordStore(storage),
      secrets: secretStore ?? StorageSecretStore(storage),
    );
    return stored?.$2;
  }
}
