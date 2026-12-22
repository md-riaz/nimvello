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
  Future<void>? _running;

  LogoutCoordinator({
    required this.lifecycle,
    required this.auth,
    required this.nav,
    required this.logoutRedirectRoute,
  });

  final RxBool isRunning = false.obs;

  @override
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) {
    final inFlight = _running;
    if (inFlight != null) return inFlight;

    final logout = _run(remoteLogout: remoteLogout, clearSession: clearSession);
    _running = logout;
    return logout.whenComplete(() {
      _running = null;
    });
  }

  Future<void> _run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    isRunning.value = true;
    auth.state.value = SessionState.loggingOut;

    try {
      await lifecycle.beforeLogout();

      try {
        await remoteLogout();
      } catch (_) {
        // Local logout is security-critical and must continue offline.
      }

      _navigateToGuestRoute();
      await _nextFrame();
      await lifecycle.afterLogoutNavigation();
      try {
        await clearSession();
      } finally {
        await lifecycle.onLogoutDispose();
      }
    } finally {
      auth.state.value = SessionState.guest;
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

  /// The page to come back to: the one on top, if it is a page with a name.
  SessionExpired _expiredPage() {
    RouteSettings? page;
    // Looks at the top route and pops nothing.
    Get.key.currentState?.popUntil((route) {
      if (route is PageRoute) page = route.settings;
      return true;
    });
    final name = page?.name;
    if (name == null || name == logoutRedirectRoute) {
      return const SessionExpired();
    }
    return SessionExpired(from: name, arguments: page?.arguments);
  }

  Future<void> _nextFrame() async {
    await Future<void>.delayed(Duration.zero);
  }
}
