import 'package:nimvello_http/nimvello_http.dart';

import 'auth_config.dart';
import 'auth_driver.dart';
import 'auth_user.dart';

/// Signs in to an API that answers a login with a bearer token, as Laravel
/// Sanctum does. [AuthConfig] sets its endpoints and how answers are read.
base class TokenApiAuthDriver extends AuthDriver {
  TokenApiAuthDriver({required this.api, this.config = const AuthConfig()});

  final ApiHttpClient api;
  final AuthConfig config;

  /// How long [signOut] waits for the server.
  static const _signOutTimeout = Duration(seconds: 10);

  @override
  HttpAuth get http => HttpAuth(
    endSessionOnUnauthorized: config.endSessionOnUnauthorized,
    endpoints: {config.loginEndpoint, config.logoutEndpoint, config.meEndpoint},
  );

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      (config.userParser ?? AuthUser.fromJson)(json);

  /// Posts [credentials] to the login endpoint.
  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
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
    return AuthSuccess(
      AuthSession(principal: parsePrincipal(rawUser), secret: token),
    );
  }

  @override
  Future<AuthSession?> restore(AuthSession saved) async =>
      saved.secret?.isNotEmpty ?? false ? saved : null;

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) async {
    // An expired token can't be revoked, and without one (a local-only
    // session) there is nothing to revoke.
    if (!revoke || (session.secret?.isEmpty ?? true)) return;
    // The session's own token: the stored one can belong to another session.
    await api.postWithin(
      _signOutTimeout,
      config.logoutEndpoint,
      token: session.secret,
    );
  }

  @override
  Future<Authenticatable?> fetchPrincipal() async {
    final response = await api.get<Map<String, dynamic>>(
      config.meEndpoint,
      parser: (value) => Map<String, dynamic>.from(value as Map),
    );
    final payload = response.data;
    if (payload == null) return null;

    final meUserExtractor = config.meUserExtractor;
    final rawUser = meUserExtractor != null
        ? meUserExtractor(payload)
        : (payload.containsKey('user')
              ? (payload['user'] is Map
                    ? Map<String, dynamic>.from(payload['user'] as Map)
                    : null)
              : Map<String, dynamic>.from(payload));

    return rawUser == null ? null : parsePrincipal(rawUser);
  }
}
