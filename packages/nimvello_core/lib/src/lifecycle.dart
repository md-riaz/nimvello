import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

/// What a cleanup of the user's data came to, see [LogoutCleanup].
sealed class CleanupResult {
  const CleanupResult();
}

/// Every hook returned.
final class Clean extends CleanupResult {
  const Clean();
}

/// The [hooks], named by their [LogoutAware.id], threw, took too long or are not
/// registered anymore. What they clear may still be on the device.
final class Pending extends CleanupResult {
  const Pending(this.hooks);

  final List<String> hooks;

  @override
  String toString() => 'Pending(${hooks.join(', ')})';
}

/// Something that clears what it keeps of a user when the session ends. Every
/// method must be safe to run again.
abstract interface class LogoutAware {
  /// Names this participant. A cleanup that didn't finish is recorded under it,
  /// so it must be the same in every run of the app and in the next version.
  String get id;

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
  @override
  final String id;
  final Future<void> Function()? onBeforeLogout;
  final Future<void> Function()? onAfterLogoutNavigation;
  final Future<void> Function()? onLogoutDisposeHook;

  const LogoutHook({
    required this.id,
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

/// The other end of the session from [LogoutAware]: what starts when a user
/// signs in, and what is only forgotten when their session was replaced.
class SessionHook {
  const SessionHook({this.onSignIn, this.onForgetUser});

  /// Runs after a sign-in, and the sign-in waits for it. Not for a session that
  /// is restored at startup.
  final Future<void> Function()? onSignIn;

  /// Runs when another writer over the same stores replaced the session. No
  /// logout hook runs then, and what is stored is the other session's: only
  /// drop what is kept in memory.
  final void Function()? onForgetUser;
}

class LifecycleRegistry extends GetxService {
  final List<LogoutAware> _logoutAware = [];
  final List<SessionHook> _sessionHooks = [];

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

  /// Adds [service]. Registering it again changes nothing; another one with its
  /// [LogoutAware.id] throws an [ArgumentError].
  void register(LogoutAware service) {
    if (_logoutAware.contains(service)) return;
    if (_logoutAware.any((other) => other.id == service.id)) {
      throw ArgumentError.value(
        service.id,
        'id',
        'Another logout hook has this id',
      );
    }
    _logoutAware.add(service);
  }

  void unregister(LogoutAware service) {
    _logoutAware.remove(service);
  }

  void addSessionHook(SessionHook hook) => _sessionHooks.add(hook);

  /// Runs every [SessionHook.onSignIn] in the order they were added. A failure
  /// goes to [onHookError] and does not fail the sign-in.
  Future<void> signedIn() async {
    for (final hook in List.of(_sessionHooks)) {
      try {
        await hook.onSignIn?.call();
      } catch (error, stackTrace) {
        onHookError(error, stackTrace);
      }
    }
  }

  /// Runs every [SessionHook.onForgetUser].
  void forgetUser() {
    for (final hook in List.of(_sessionHooks)) {
      try {
        hook.onForgetUser?.call();
      } catch (error, stackTrace) {
        onHookError(error, stackTrace);
      }
    }
  }

  /// One run of the registered hooks.
  ///
  /// [pending] are the hooks that an earlier run left: one that isn't registered
  /// stays pending. [onRecovered] gets the id of a hook that the result named as
  /// pending because it took too long, once it succeeded after all.
  LogoutCleanup cleanup({
    Iterable<String> pending = const [],
    void Function(String id)? onRecovered,
  }) => LogoutCleanup._(this, [...pending], onRecovered);
}

/// One run of the logout hooks of a [LifecycleRegistry]: call its phases in
/// order, then [finish]. A hook that throws or times out doesn't stop the run.
class LogoutCleanup {
  LogoutCleanup._(this._registry, this._pending, this._onRecovered);

  final LifecycleRegistry _registry;
  final List<String> _pending;
  final void Function(String id)? _onRecovered;

  final Set<String> _failed = {};

  /// How many calls of a hook are still running after their time was up.
  final Map<String, int> _late = {};
  bool _finished = false;

  Future<void> beforeLogout() => _run((service) => service.beforeLogout());

  Future<void> afterLogoutNavigation() {
    return _run((service) => service.afterLogoutNavigation());
  }

  Future<void> onLogoutDispose() =>
      _run((service) => service.onLogoutDispose());

  /// Ends the run and answers what it came to.
  CleanupResult finish() {
    _finished = true;
    final registered = {
      for (final service in _registry._logoutAware) service.id,
    };
    final missing = _pending.where((id) => !registered.contains(id)).toList();
    for (final id in missing) {
      _report(
        StateError('No logout hook is registered as "$id", it stays pending.'),
        StackTrace.current,
      );
    }
    final left = {..._failed, ..._late.keys, ...missing};
    return left.isEmpty ? const Clean() : Pending(left.toList());
  }

  Future<void> _run(Future<void> Function(LogoutAware service) hook) async {
    for (final service in List<LogoutAware>.from(_registry._logoutAware)) {
      final id = service.id;
      final running = Future.sync(() => hook(service));
      var timedOut = false;
      try {
        await running.timeout(
          _registry.hookTimeout,
          onTimeout: () {
            timedOut = true;
            throw TimeoutException('Logout hook "$id"', _registry.hookTimeout);
          },
        );
      } catch (error, stackTrace) {
        // Logout hooks must not block local session teardown.
        _report(error, stackTrace);
        if (!timedOut) {
          _failed.add(id);
          continue;
        }
        _late[id] = (_late[id] ?? 0) + 1;
        unawaited(
          running.then(
            (_) => _succeededLate(id),
            onError: (Object error, StackTrace stackTrace) {
              _failed.add(id);
              _report(error, stackTrace);
            },
          ),
        );
      }
    }
  }

  void _succeededLate(String id) {
    final left = _late[id]! - 1;
    if (left > 0) {
      _late[id] = left;
      return;
    }
    _late.remove(id);
    if (_finished && !_failed.contains(id)) _onRecovered?.call(id);
  }

  void _report(Object error, StackTrace stackTrace) {
    try {
      _registry.onHookError(error, stackTrace);
    } catch (_) {
      // Nor must the report of their failure.
    }
  }
}
