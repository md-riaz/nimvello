/// The arguments of the login route when the server ended the session, for
/// example because the token expired.
///
/// Read them from the route to say why the user has to sign in again, and to
/// continue on the page they were on:
///
/// ```dart
/// final arguments = ModalRoute.of(context)?.settings.arguments;
/// if (arguments is SessionExpired) {
///   // arguments.from is the page that was open.
/// }
/// ```
class SessionExpired {
  /// The route that was open, or `null` when it has no name or a
  /// dialog was on top of it.
  final String? from;

  /// The arguments of [from].
  final Object? arguments;

  const SessionExpired({this.from, this.arguments});
}
