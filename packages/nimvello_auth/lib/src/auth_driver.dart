import 'auth_user.dart';

/// How an app signs in. `AuthService` owns the session and its storage; a
/// driver only talks to whatever proves who the user is: a token API, a SIP
/// registrar, a hardware key.
///
/// [TokenApiAuthDriver] is the default. See "Custom drivers" in the auth guide.
abstract class AuthDriver {
  const AuthDriver();

  /// How the session takes part in HTTP requests, or `null` when it doesn't:
  /// then nothing is added to a request, and a 401 ends nothing.
  HttpAuth? get http => null;

  /// Reads a user that [Authenticatable.toJson] saved.
  Authenticatable parsePrincipal(Map<String, dynamic> json);

  /// Signs in with [credentials], whose type the driver defines. Throws when
  /// they are refused. [sink] belongs to the session that this creates.
  Future<AuthResult> signIn(Object credentials, AuthSink sink);

  /// Answers the [challenge] of an [AuthChallenged] result.
  Future<AuthResult> answer(Object challenge, Object answer, AuthSink sink) =>
      throw UnsupportedError('$runtimeType has no challenges to answer.');

  /// Whether the [saved] session is still one, and as what. Runs during boot,
  /// so it must be quick and must not wait for the network; [resume] does that.
  /// `null` deletes the saved session, if it has a secret.
  Future<AuthSession?> restore(AuthSession saved) async => saved;

  /// Reconnects a restored [session], after boot and without anything waiting
  /// for it. What it throws marks the link as [AuthLink.degraded].
  Future<void> resume(AuthSession session, AuthSink sink) async {}

  /// Ends what [signIn] or [resume] started. With [revoke] the user signed out,
  /// so tell the server; without it the server has already ended the session.
  /// Local sign-out goes on when this fails or takes too long.
  Future<void> signOut(AuthSession session, {required bool revoke}) async {}

  /// Loads the signed-in user anew, or `null` when there is nothing to load.
  Future<Authenticatable?> fetchPrincipal() async => null;
}

/// Says that the session's [AuthSession.secret] is a bearer token for the API.
class HttpAuth {
  const HttpAuth({
    this.endSessionOnUnauthorized = true,
    this.endpoints = const {},
  });

  /// Whether a 401 answer to a user-scoped request ends the session.
  final bool endSessionOnUnauthorized;

  /// The paths that sign in and out. Their requests are never kept to be sent
  /// later.
  final Set<String> endpoints;
}

/// What a signed-in user consists of.
class AuthSession {
  const AuthSession({required this.principal, this.secret, this.expiresAt});

  /// The user.
  final Authenticatable principal;

  /// What the driver needs to stay signed in, such as a token or a password.
  /// Only the driver reads it. It is kept in secure storage.
  final String? secret;

  /// When the session ends by itself, if that is known. Nothing watches the
  /// clock: the driver calls [AuthSink.end].
  final DateTime? expiresAt;
}

/// What [AuthDriver.signIn] came to.
sealed class AuthResult {
  const AuthResult();
}

/// The user is signed in.
final class AuthSuccess extends AuthResult {
  const AuthSuccess(this.session);

  final AuthSession session;
}

/// The server asks for more, such as a one-time code. [challenge] is whatever
/// the app needs to ask the user; pass it to `AuthService.answer`.
final class AuthChallenged extends AuthResult {
  const AuthChallenged(this.challenge);

  final Object challenge;
}

/// Thrown by `AuthService.login` when signing in takes another step.
class AuthChallengeException implements Exception {
  const AuthChallengeException(this.challenge);

  final Object challenge;

  @override
  String toString() => 'Signing in needs an answer to $challenge.';
}

/// How well a session is connected to its server.
enum AuthLink { connecting, connected, degraded }

/// Why a session ended without the user asking for it.
enum AuthEnd { expired, rejected }

/// How a driver reports on one session. Everything is ignored once that session
/// is over or another one took its place, so a late callback does no harm.
abstract interface class AuthSink {
  /// The connection changed. [AuthLink.degraded] keeps the session.
  void link(AuthLink link);

  /// The session changed, for example its secret or its user. It is saved.
  Future<void> update(AuthSession session);

  /// The server ended the session: the user is signed out.
  void end(AuthEnd reason);
}
