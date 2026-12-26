import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

abstract interface class LogoutAware {
  Future<void> beforeLogout();
  Future<void> afterLogoutNavigation();
  Future<void> onLogoutDispose();
}

mixin LogoutAwareDefaults implements LogoutAware {
  @override
  Future<void> beforeLogout() async {}

  @override
  Future<void> afterLogoutNavigation() async {}

  @override
  Future<void> onLogoutDispose() async {}
}

/// A [LogoutAware] participant built from optional closures, so
/// call-site logic can hook into the logout lifecycle without needing a
/// dedicated service class.
class LogoutHook implements LogoutAware {
  final Future<void> Function()? onBeforeLogout;
  final Future<void> Function()? onAfterLogoutNavigation;
  final Future<void> Function()? onLogoutDisposeHook;

  const LogoutHook({
    this.onBeforeLogout,
    this.onAfterLogoutNavigation,
    this.onLogoutDisposeHook,
  });

  @override
  Future<void> beforeLogout() async {
    await onBeforeLogout?.call();
  }

  @override
  Future<void> afterLogoutNavigation() async {
    await onAfterLogoutNavigation?.call();
  }

  @override
  Future<void> onLogoutDispose() async {
    await onLogoutDisposeHook?.call();
  }
}

class LifecycleRegistry extends GetxService {
  final List<LogoutAware> _logoutAware = [];

  /// Hook calls that have not ended yet.
  final Set<Future<void>> _atWork = {};

  /// How long a logout waits for one hook before it goes on without it. A hook
  /// that is still running then is not stopped.
  Duration hookTimeout = const Duration(seconds: 20);

  /// Receives what a hook threw, or a [TimeoutException] for one that took
  /// longer than [hookTimeout]. Prints it by default; set your own to send it
  /// to a crash reporter.
  void Function(Object error, StackTrace stackTrace) onHookError =
      _printHookError;

  static void _printHookError(Object error, StackTrace stackTrace) =>
      debugPrint('A logout hook failed: $error\n$stackTrace');

  void register(LogoutAware service) {
    if (!_logoutAware.contains(service)) {
      _logoutAware.add(service);
    }
  }

  void unregister(LogoutAware service) {
    _logoutAware.remove(service);
  }

  // Each phase runs every hook, and completes with what the failed ones threw.
  // A logout goes on regardless; a caller that needs the cleanup done checks.

  /// Waits for hook calls that timed out and still run, and completes with a
  /// [TimeoutException] when one still does: what it was to remove is not gone,
  /// and it may remove it at any later moment. A logout does not wait for this.
  Future<List<Object>> settle() async {
    try {
      await Future.wait(_atWork.toList()).timeout(hookTimeout);
      return const [];
    } on TimeoutException catch (error) {
      return [error];
    }
  }

  Future<List<Object>> beforeLogout() =>
      _run((service) => service.beforeLogout());

  Future<List<Object>> afterLogoutNavigation() {
    return _run((service) => service.afterLogoutNavigation());
  }

  Future<List<Object>> onLogoutDispose() =>
      _run((service) => service.onLogoutDispose());

  Future<List<Object>> _run(
    Future<void> Function(LogoutAware service) hook,
  ) async {
    final failures = <Object>[];
    for (final service in List<LogoutAware>.from(_logoutAware)) {
      try {
        final call = hook(service);
        late final Future<void> tracked;
        tracked = call.then<void>((_) {}, onError: (Object _) {}).whenComplete(
          () {
            // A block: returning the removed future would wait for itself.
            _atWork.remove(tracked);
          },
        );
        _atWork.add(tracked);
        await call.timeout(hookTimeout);
      } catch (error, stackTrace) {
        // Logout hooks must not block local session teardown.
        failures.add(error);
        try {
          onHookError(error, stackTrace);
        } catch (_) {
          // Nor must the report of their failure.
        }
      }
    }
    return failures;
  }
}
