import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'auth_user.dart';
import 'session_state.dart';
import 'auth_config.dart';
import 'logout_handler.dart';

class AuthService extends GetxService {
  static const _userKey = 'velora.auth.user';

  final ApiHttpClient api;
  final StorageService storage;
  final TokenStore tokenStore;
  final AuthConfig config;

  /// Optional hook invoked after a successful login (e.g. to sync feature
  /// entitlements or initialize notifications). A failure here must never
  /// fail login itself — see the try/catch around its invocation below.
  final Future<void> Function(Authenticatable user)? onLoginSuccess;

  /// Optional hook invoked when [me] brought a new version of the user. Like
  /// [onLoginSuccess] it cannot fail its caller.
  final void Function(Authenticatable user)? onUserRefreshed;
  LogoutHandler? _logoutCoordinator;
  Future<void>? _runningLogout;

  /// How long [logout] waits for the server before it ends the local session.
  static const _remoteLogoutTimeout = Duration(seconds: 10);

  AuthService({
    required this.api,
    required this.storage,
    TokenStore? tokenStore,
    required this.config,
    this.onLoginSuccess,
    this.onUserRefreshed,
  }) : tokenStore = tokenStore ?? storage {
    ever<SessionState>(state, (value) {
      isAuthenticated.value = value == SessionState.authenticated;
    });
  }

  final Rxn<Authenticatable> currentUser = Rxn<Authenticatable>();
  final Rx<SessionState> state = SessionState.guest.obs;
  final RxBool isAuthenticated = false.obs;

  AuthUser? get user => userAs<AuthUser>();
  T? userAs<T extends Authenticatable>() {
    final u = currentUser.value;
    return u is T ? u : null;
  }

  /// Identifies [currentUser], or `null` for a guest and for a user without an
  /// id. See [AuthConfig.userIdExtractor].
  String? get userId {
    final user = currentUser.value;
    if (user == null) return null;
    final extract = config.userIdExtractor;
    final json = extract == null ? user.toJson() : const <String, dynamic>{};
    for (final id in [extract?.call(user), json['id'], json['uuid']]) {
      // AuthUser has the id 0 when the server sent none.
      if (id != null && id != 0 && id != '') return id.toString();
    }
    return null;
  }

  bool get check => state.value == SessionState.authenticated;
  bool get isLoggingOut => state.value == SessionState.loggingOut;

  void attachLogoutCoordinator(LogoutHandler coordinator) {
    _logoutCoordinator = coordinator;
  }

  /// Whether the server ended the last session, for example because its token
  /// expired. Stays `true` until the next login.
  bool get sessionExpired => _sessionExpired;
  bool _sessionExpired = false;

  /// Counts the sessions that started or ended, so a late answer can't end or
  /// revive the wrong one.
  int _sessions = 0;

  Future<AuthService> init() async {
    if (config.endSessionOnUnauthorized) api.onUnauthorized = _onUnauthorized;
    final token = await tokenStore.getToken();
    final json = storage.getJson(_userKey);
    if (token != null && token.isNotEmpty && json != null) {
      try {
        final parse = config.userParser ?? AuthUser.fromJson;
        currentUser.value = parse(json);
        state.value = SessionState.authenticated;
      } catch (_) {
        await _clearLocalSession();
        state.value = SessionState.guest;
      }
    } else {
      // Without its user this is no session, and its token must not be sent.
      // It happens when a reinstalled iOS app finds it in the keychain.
      if (token != null && token.isNotEmpty) {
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

  Future<Authenticatable> login(Map<String, dynamic> credentials) async {
    // A logout that still runs would clear the session this login creates.
    if (_runningLogout case final running?) {
      try {
        await running;
      } catch (_) {
        // The caller of logout gets the error.
      }
    }
    state.value = SessionState.authenticating;
    final Authenticatable user;
    try {
      final response = await api.post<Map<String, dynamic>>(
        config.loginEndpoint,
        data: credentials,
        parser: (value) => Map<String, dynamic>.from(value as Map),
        userScoped: false,
      );
      final payload = response.data ?? const <String, dynamic>{};

      final tokenExtractor = config.tokenExtractor;
      final token = tokenExtractor != null
          ? tokenExtractor(payload)
          : payload['token']?.toString() ?? payload['access_token']?.toString();

      final userExtractor = config.userExtractor;
      final rawUser = userExtractor != null
          ? userExtractor(payload)
          : (payload['user'] is Map
                ? Map<String, dynamic>.from(payload['user'] as Map)
                : Map<String, dynamic>.from(payload));

      if (token == null || token.isEmpty || rawUser == null) {
        throw StateError('Login response must include token and user.');
      }

      final parse = config.userParser ?? AuthUser.fromJson;
      user = parse(rawUser);
      await tokenStore.setToken(token);
      await storage.setJson(_userKey, user.toJson());
      currentUser.value = user;
      _sessionExpired = false;
      _sessions++;
      state.value = SessionState.authenticated;
    } catch (_) {
      state.value = currentUser.value == null
          ? SessionState.guest
          : SessionState.authenticated;
      rethrow;
    }
    try {
      await onLoginSuccess?.call(user);
    } catch (_) {
      // A post-login hook failure (features/notifications) must not fail login.
    }
    if (_sessionExpired) {
      // The server refused the new token in a request of the hook.
      throw const ApiException(
        message: 'The session ended right after the login.',
        statusCode: 401,
        sessionEnded: true,
      );
    }
    return user;
  }

  Future<void> logout() => _runningLogout ?? _endSession(expired: false);

  /// Ends the session whose [token] the server rejected.
  /// Completes with whether that session is over, before its teardown is done.
  Future<bool> _onUnauthorized(String token) async {
    final session = _sessions;
    final String? current;
    try {
      current = await tokenStore.getToken();
    } catch (_) {
      return false;
    }
    // Several requests can fail at once, and a logout may already run.
    if (_runningLogout != null) return true;
    if (!check) return _sessionExpired;
    // The token of an earlier session, or one that was refreshed since.
    if (session != _sessions || current != token) return false;
    _endSession(expired: true).ignore();
    return true;
  }

  Future<void> _endSession({required bool expired}) {
    _sessionExpired = expired;
    // An expired token can't be revoked.
    final revoke = expired ? () async {} : _remoteLogout;
    return _runningLogout = _startLogout(revoke)
        .whenComplete(() => _runningLogout = null);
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

  Future<void> _remoteLogout() async {
    // Nothing to revoke without a token (e.g. a mock/local-only session), so
    // skip the network round-trip that would otherwise block logout.
    final token = await tokenStore.getToken();
    if (token == null || token.isEmpty) return;
    await api.postWithin(_remoteLogoutTimeout, config.logoutEndpoint);
  }

  Future<void> _clearLocalSession() async {
    // Clear the logical session first so the app is logged out even if the
    // secure-token delete surfaces a keychain/keystore error (which we let
    // propagate rather than swallow).
    _sessions++;
    currentUser.value = null;
    await storage.remove(_userKey);
    await tokenStore.clearToken();
  }

  /// Loads the signed-in user anew. Returns `null`, and changes nothing, when
  /// the session ended or another one started while the server answered.
  Future<Authenticatable?> me() async {
    final session = _sessions;
    final response = await api.get<Map<String, dynamic>>(
      config.meEndpoint,
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
    final payload = response.data;
    if (payload == null ||
        session != _sessions ||
        _runningLogout != null ||
        isLoggingOut) {
      return null;
    }

    final meUserExtractor = config.meUserExtractor;
    final rawUser = meUserExtractor != null
        ? meUserExtractor(payload)
        : (payload.containsKey('user')
              ? (payload['user'] is Map
                    ? Map<String, dynamic>.from(payload['user'] as Map)
                    : null)
              : Map<String, dynamic>.from(payload));

    if (rawUser == null) return null;

    final parse = config.userParser ?? AuthUser.fromJson;
    final user = parse(rawUser);
    currentUser.value = user;
    state.value = SessionState.authenticated;
    await storage.setJson(_userKey, user.toJson());
    // Logout or another sign-in may have happened during the write.
    if (session != _sessions || _runningLogout != null || isLoggingOut) {
      return null;
    }
    try {
      onUserRefreshed?.call(user);
    } catch (error) {
      debugPrint('The refreshed user was not applied: $error');
    }
    return user;
  }

  Future<String?> token() => tokenStore.getToken();
}
