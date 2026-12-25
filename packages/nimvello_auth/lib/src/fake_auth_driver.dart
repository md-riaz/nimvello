import 'auth_driver.dart';
import 'auth_user.dart';

/// An [AuthDriver] without a server, for tests. Every sign-in gets [principal].
///
/// ```dart
/// final driver = FakeAuthDriver();
/// await Nimvello.testBoot(authDriver: driver);
/// await Nimvello.login('any credentials');
/// driver.sink!.link(AuthLink.degraded);
/// ```
base class FakeAuthDriver extends AuthDriver {
  FakeAuthDriver({
    this.principal = const AuthUser(id: 1, name: 'Test'),
    this.secret = 'fake-secret',
    this.challenge,
    this.http,
    Authenticatable Function(Map<String, dynamic> json)? parser,
  }) : _parser = parser ?? AuthUser.fromJson;

  Authenticatable principal;
  String? secret;

  /// While set, [signIn] asks for it, and [answer] takes any answer.
  Object? challenge;

  /// Thrown by [signIn] and [answer] while set.
  Object? error;

  final Authenticatable Function(Map<String, dynamic>) _parser;

  @override
  final HttpAuth? http;

  /// The sink of the latest session.
  AuthSink? sink;

  /// What [signIn] received, in order.
  final credentials = <Object>[];

  int resumes = 0;

  /// The sinks that [cancel] received.
  final cancelled = <AuthSink>[];

  /// The `revoke` of each [signOut].
  final signOuts = <bool>[];

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) => _parser(json);

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    this.credentials.add(credentials);
    this.sink = sink;
    if (error case final error?) throw error;
    if (challenge case final challenge?) return AuthChallenged(challenge);
    return _success();
  }

  @override
  Future<AuthResult> answer(
    Object challenge,
    Object answer,
    AuthSink sink,
  ) async {
    this.sink = sink;
    if (error case final error?) throw error;
    return _success();
  }

  @override
  Future<void> resume(AuthSession session, AuthSink sink) async {
    resumes++;
    this.sink = sink;
  }

  @override
  Future<void> cancel(AuthSink sink) async => cancelled.add(sink);

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) async =>
      signOuts.add(revoke);

  AuthResult _success() =>
      AuthSuccess(AuthSession(principal: principal, secret: secret));
}
