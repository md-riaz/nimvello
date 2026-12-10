import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

import '../config/config.dart';

/// Synchronous route guard. Return a redirect route to block navigation,
/// or null to allow it through.
///
/// Guards run against the current reactive auth state, so they are always
/// up to date without an async call.
///
/// ```dart
/// GetPage(
///   name: '/dashboard',
///   page: () => DashboardPage(),
///   middlewares: Nimvello.guard([NimvelloAuthGuard()]),
/// )
/// ```
abstract class NimvelloRouteGuard {
  const NimvelloRouteGuard();

  /// Called before the route is entered. Return a route name to redirect,
  /// or null to allow through.
  String? redirect(String route);
}

/// Redirects unauthenticated users to the login route.
///
/// Reads [AuthConfig.logoutRedirectRoute] from the registered config.
///
/// ## Fail-closed behaviour
///
/// The guard **denies** access (redirects to the login route) whenever it
/// cannot confirm an authenticated session — an authentication control must
/// never fail open. This includes the case where Nimvello has not been booted
/// (no [AuthService] registered): a boot failure or initialization race must
/// not turn a protected route into an open one.
///
/// For UI-only demos and widget tests that legitimately run without booting
/// Nimvello, set [allowWhenUnbooted] to `true` to allow navigation through when
/// no [AuthService] is registered.
class NimvelloAuthGuard extends NimvelloRouteGuard {
  /// Route to redirect to when the auth check cannot be completed. Used only if
  /// the registered [NimvelloConfig] is also unavailable.
  final String fallbackRoute;

  /// When `true`, navigation is allowed if Nimvello has not been booted (no
  /// [AuthService] registered). Off by default so an un-booted app fails closed.
  final bool allowWhenUnbooted;

  const NimvelloAuthGuard({
    this.fallbackRoute = '/login',
    this.allowWhenUnbooted = false,
  });

  @override
  String? redirect(String route) {
    // Not booted at all: fail closed by default; allow only when explicitly
    // opted in for UI-only demos/tests.
    if (!Get.isRegistered<AuthService>()) {
      return allowWhenUnbooted ? null : _loginRoute();
    }

    try {
      final auth = Get.find<AuthService>();
      if (auth.isAuthenticated.value) return null;
      return _loginRoute();
    } catch (_) {
      // Booted, but the check failed — fail closed.
      return _loginRoute();
    }
  }

  String _loginRoute() {
    try {
      return Get.find<NimvelloConfig>().auth.logoutRedirectRoute;
    } catch (_) {
      return fallbackRoute;
    }
  }
}

/// Redirects already-authenticated users away from guest-only routes (e.g.
/// login, register). Defaults to redirecting to '/'.
///
/// A guest guard failing open (letting an authenticated user reach a guest
/// route) is not a security risk, so when booted-but-erroring it defaults to
/// allowing the guest route through.
class NimvelloGuestGuard extends NimvelloRouteGuard {
  final String authenticatedRoute;

  const NimvelloGuestGuard({this.authenticatedRoute = '/'});

  @override
  String? redirect(String route) {
    if (!Get.isRegistered<AuthService>()) return null;
    try {
      final auth = Get.find<AuthService>();
      return auth.isAuthenticated.value ? authenticatedRoute : null;
    } catch (_) {
      return null;
    }
  }
}

/// GetX [GetMiddleware] that chains one or more [NimvelloRouteGuard]s.
///
/// Guards are evaluated in order; the first non-null redirect wins.
class NimvelloMiddleware extends GetMiddleware {
  final List<NimvelloRouteGuard> guards;

  NimvelloMiddleware({required this.guards, super.priority = 1});

  @override
  RouteSettings? redirect(String? route) {
    for (final guard in guards) {
      final to = guard.redirect(route ?? '');
      if (to != null) return RouteSettings(name: to);
    }
    return null;
  }
}
