import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';

/// A [LogoutHandler] that ends the session and has nothing to clean up.
class TestLogoutHandler implements LogoutHandler {
  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    await remoteLogout();
    await clearSession();
    return const Clean();
  }

  @override
  Future<void> leave({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    await remoteLogout();
    await clearSession();
  }

  @override
  Future<CleanupResult> clean({
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async => const Clean();
}

/// Runs the hooks of [lifecycle] like the coordinator of `nimvello`, without
/// pages.
class HookLogoutHandler implements LogoutHandler {
  HookLogoutHandler(this.lifecycle);

  final LifecycleRegistry lifecycle;

  /// How often the app was told to leave a replaced session.
  int left = 0;

  @override
  Future<void> leave({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    left++;
    await remoteLogout();
    await clearSession();
  }

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    final cleanup = lifecycle.cleanup(
      pending: pending,
      onRecovered: onRecovered,
    );
    await cleanup.beforeLogout();
    await remoteLogout();
    await clearSession();
    await cleanup.onLogoutDispose();
    return cleanup.finish();
  }

  @override
  Future<CleanupResult> clean({
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    final cleanup = lifecycle.cleanup(
      pending: pending,
      onRecovered: onRecovered,
    );
    await cleanup.beforeLogout();
    await cleanup.onLogoutDispose();
    return cleanup.finish();
  }
}
