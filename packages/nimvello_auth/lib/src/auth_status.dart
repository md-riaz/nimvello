import 'auth_driver.dart';
import 'session_state.dart';

/// The session and its connection together, such as for a status bar.
class AuthStatus {
  const AuthStatus(this.state, [this.link]);

  final SessionState state;

  /// `null` without a session, and for a driver that doesn't report it.
  final AuthLink? link;

  @override
  bool operator ==(Object other) =>
      other is AuthStatus && other.state == state && other.link == link;

  @override
  int get hashCode => Object.hash(state, link);

  @override
  String toString() => 'AuthStatus(${state.name}, ${link?.name})';
}
