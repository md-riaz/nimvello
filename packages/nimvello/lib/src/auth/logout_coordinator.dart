import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../core/lifecycle.dart';
import '../routing/nav.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

import 'session_expired.dart';

class LogoutCoordinator extends GetxService implements LogoutHandler {
  final LifecycleRegistry lifecycle;
  final AuthService auth;
  final NimvelloNav nav;
  final String logoutRedirectRoute;
  Future<CleanupResult>? _running;

  /// What [leave] calls to cancel the user's requests, and to forget what the
  /// framework holds of them in memory.
  final Future<void> Function()? cancelUserRequests;
  final void Function()? forgetUser;

  LogoutCoordinator({
    required this.lifecycle,
    required this.auth,
    required this.nav,
    required this.logoutRedirectRoute,
    this.cancelUserRequests,
    this.forgetUser,
  });

  final RxBool isRunning = false.obs;

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) {
    final inFlight = _running;
    if (inFlight != null) return inFlight;

    final logout = _run(
      lifecycle.cleanup(pending: pending, onRecovered: onRecovered),
      remoteLogout: remoteLogout,
      clearSession: clearSession,
    );
    _running = logout;
    return logout.whenComplete(() {
      _running = null;
    });
  }

  @override
  Future<void> leave({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    isRunning.value = true;

    try {
      await cancelUserRequests?.call();
      try {
        await remoteLogout();
      } catch (_) {
        // As in a logout.
      }
      _navigateToGuestRoute();
      await _nextFrame();
      forgetUser?.call();
      await clearSession();
    } finally {
      isRunning.value = false;
    }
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
    await cleanup.afterLogoutNavigation();
    await cleanup.onLogoutDispose();
    return cleanup.finish();
  }

  Future<CleanupResult> _run(
    LogoutCleanup cleanup, {
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    isRunning.value = true;

    try {
      await cleanup.beforeLogout();

      try {
        await remoteLogout();
      } catch (_) {
        // Local logout is security-critical and must continue offline.
      }

      _navigateToGuestRoute();
      await _nextFrame();
      await cleanup.afterLogoutNavigation();
      try {
        await clearSession();
      } finally {
        await cleanup.onLogoutDispose();
      }
      return cleanup.finish();
    } finally {
      isRunning.value = false;
    }
  }

  void _navigateToGuestRoute() {
    try {
      // The navigation future completes when the new route is removed.
      nav
          .offAll<void>(
            logoutRedirectRoute,
            arguments: auth.sessionExpired ? _expiredPage() : null,
          )
          ?.ignore();
    } catch (_) {
      // Navigation is best-effort in tests and headless runtimes.
    }
  }

  /// The page to come back to: the one on top, if its name alone opens it.
  SessionExpired _expiredPage() {
    RouteSettings? page;
    // Looks at the top route and pops nothing.
    Get.key.currentState?.popUntil((route) {
      if (route is PageRoute) page = route.settings;
      return true;
    });
    final name = page?.name;
    if (name == logoutRedirectRoute || page?.arguments != null) {
      return const SessionExpired();
    }
    return SessionExpired(from: name);
  }

  Future<void> _nextFrame() async {
    await Future<void>.delayed(Duration.zero);
  }
}
