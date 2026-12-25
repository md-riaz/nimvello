class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final Map<String, List<String>> errors;

  /// `true` when this exception was normalized from a connection-level
  /// `DioException` -- the request never reached the server at all (DNS /
  /// connect failure, unreachable host, or a connect/send/receive timeout)
  /// -- as opposed to a well-formed HTTP error response (e.g. a 404/500,
  /// which *did* reach the server) or any other normalized `DioException`.
  ///
  /// `ApiHttpClient` sets this from the originating `DioException`'s
  /// `DioExceptionType` before that type information would otherwise be
  /// discarded. Callers that need to distinguish "offline" from "server
  /// said no" (e.g. `nimvello_db`'s cache-fallback logic) should key off this
  /// flag rather than re-deriving it from `statusCode == null`, which is
  /// also true for other, unrelated normalized errors (e.g. a cancelled
  /// request).
  final bool isConnectionError;

  /// `true` when the request belonged to a user session that is over: the
  /// server rejected its token, or `ApiHttpClient.cancelUserScope` cancelled
  /// it. The user is on the way to the login page, so there is nothing to
  /// report about this one request.
  final bool sessionEnded;

  /// The error behind this one, when there is one: what a parser threw while
  /// reading a response, why the token of a request could not be read, or what
  /// the connection reported.
  final Object? cause;

  const ApiException({
    required this.message,
    this.statusCode,
    this.errors = const {},
    this.isConnectionError = false,
    this.sessionEnded = false,
    this.cause,
  });

  @override
  String toString() => message;
}
