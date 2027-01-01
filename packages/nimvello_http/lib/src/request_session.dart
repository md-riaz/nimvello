/// The session that a request is made in. `ApiHttpClient` asks for it when a
/// user-scoped request is made, and keeps it for that request and its retries.
/// `AuthService.requestSession` answers one.
abstract interface class RequestSession {
  /// Whether this session is over. Its requests are not sent anymore.
  bool get hasEnded;

  /// The bearer token to send, or `null` for none. A request fails when it
  /// can't be read.
  Future<String?> credential();

  /// The server answered 401 to a request that carried [credential], and no
  /// interceptor recovered from it. Completes with whether the session is over,
  /// which becomes `ApiException.sessionEnded`. The failed request waits for
  /// it.
  Future<bool> reject(String credential);
}
