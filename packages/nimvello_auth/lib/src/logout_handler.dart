import 'package:nimvello_core/nimvello_core.dart';

/// Runs the app's cleanup of a user's data. `Nimvello.boot()` attaches one that
/// runs the logout hooks; without one there is nothing to clean up.
abstract interface class LogoutHandler {
  /// A logout: ends the session with [remoteLogout] and [clearSession] between
  /// the steps of the cleanup. [pending] and [onRecovered] are as for [clean].
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  });

  /// Another writer over the same stores replaced the session. Signs it out
  /// with [remoteLogout], leaves the user's pages, cancels their requests and
  /// forgets what is held of them in memory, then [clearSession].
  ///
  /// It runs no logout hook and deletes nothing stored: the data on the device
  /// belongs to the other session.
  Future<void> leave({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  });

  /// The cleanup alone, without navigation. [pending] are the hooks that an
  /// earlier one left. [onRecovered] gets a hook of the result that finishes
  /// after all.
  Future<CleanupResult> clean({
    required List<String> pending,
    required void Function(String hook) onRecovered,
  });
}
