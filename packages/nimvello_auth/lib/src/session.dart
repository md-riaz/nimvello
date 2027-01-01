import 'auth_driver.dart';
import 'auth_user.dart';

/// Whether somebody is signed in. See `AuthService.session`.
sealed class Session {
  const Session();
}

/// Nobody is signed in.
final class SignedOut extends Session {
  const SignedOut([this.reason]);

  /// Why the server ended the last session, or `null`.
  final AuthEnd? reason;
}

/// A session is open.
final class SignedIn extends Session {
  const SignedIn(this.handle);

  final SessionHandle handle;
}

/// A logout runs.
final class Ending extends Session {
  const Ending(this.handle, [this.reason]);

  /// The session that ends, or `null` for a logout without one.
  final SessionHandle? handle;

  /// Why the server ended it, or `null` when the user asked for it.
  final AuthEnd? reason;
}

/// The sign-in that is under way. See `AuthService.attempt`.
sealed class SignInAttempt {
  const SignInAttempt();
}

/// Nobody is signing in.
final class NoAttempt extends SignInAttempt {
  const NoAttempt();
}

/// The driver signs in, or its session is being stored.
final class Attempting extends SignInAttempt {
  const Attempting();
}

/// The driver asks for another step; pass [challenge] to `AuthService.answer`.
final class Challenged extends SignInAttempt {
  const Challenged(this.challenge);

  final Object challenge;
}

/// One session, from its sign-in or restore to its end. Keep it to tie work to
/// the session that started it.
abstract interface class SessionHandle {
  /// Random, and never used again.
  String get id;

  /// The latest user of this session.
  Authenticatable get user;

  /// See `AuthService.userId`.
  String? get userId;

  /// Whether this is still the current session and no logout has started.
  bool get isOpen;

  /// Runs [write] only while this session is open, and answers whether it did.
  /// A logout waits for it.
  ///
  /// [write] runs in the queue of the session's changes, so it must not await
  /// `logout`, `signIn`, `me` or another `commit`: they would wait for it.
  Future<bool> commit(Future<void> Function() write);
}

/// Thrown by `AuthService.signIn`, `login` and `answer` while somebody is
/// signed in. Call `logout` first.
final class AlreadySignedInException implements Exception {
  const AlreadySignedInException();

  @override
  String toString() => 'Somebody is signed in. Log out first.';
}
