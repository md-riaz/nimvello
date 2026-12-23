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
  /// The route that was open, or `null` when its name alone can't open it
  /// again: it has no name, it was opened with arguments, or a dialog was on
  /// top of it. A page opened with `Get.to` has a made-up name that no route
  /// answers, so open pages by name.
  ///
  /// Arguments can hold data of the user whose session ended, and somebody else
  /// may sign in next, so they are not kept. Put what a page needs in its path,
  /// for example `/posts/7`.
  final String? from;

  const SessionExpired({this.from});
}
