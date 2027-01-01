import 'package:nimvello/nimvello.dart';

/// What the demo's login form sends.
class DemoCredentials {
  const DemoCredentials(this.user);

  /// The account that the pretend server answers with.
  final AuthUser user;
}

/// Signs in without a server, so that the demo has a real session: route
/// guards, logout and restore work as with an API.
///
/// An app with a token API needs no driver: `TokenApiAuthDriver` is the default.
base class DemoAuthDriver extends AuthDriver {
  AuthUser? _account;

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      AuthUser.fromJson(json);

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    // Network latency, so that the loading state shows.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final user = _account = (credentials as DemoCredentials).user;
    return AuthSuccess(AuthSession(principal: user));
  }

  @override
  Future<AuthSession?> restore(AuthSession saved) async {
    _account = saved.principal as AuthUser;
    return saved;
  }

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) async {
    _account = null;
  }

  @override
  Future<Authenticatable?> fetchPrincipal() async => _account;

  /// The profile request of the pretend server. `AuthService.me()` loads it.
  void updateProfile({required String name, required String email}) {
    final account = _account;
    if (account == null) return;
    _account = AuthUser(
      id: account.id,
      name: name,
      email: email,
      roles: account.roles,
      permissions: account.permissions,
      features: account.features,
    );
  }
}
