import 'package:get/get.dart';

abstract interface class NimvelloLogoutAware {
  Future<void> beforeLogout();
  Future<void> afterLogoutNavigation();
  Future<void> onLogoutDispose();
}

mixin NimvelloLogoutAwareDefaults implements NimvelloLogoutAware {
  @override
  Future<void> beforeLogout() async {}

  @override
  Future<void> afterLogoutNavigation() async {}

  @override
  Future<void> onLogoutDispose() async {}
}

/// A [NimvelloLogoutAware] participant built from optional closures, so
/// call-site logic can hook into the logout lifecycle without needing a
/// dedicated service class.
class NimvelloLogoutHook implements NimvelloLogoutAware {
  final Future<void> Function()? onBeforeLogout;
  final Future<void> Function()? onAfterLogoutNavigation;
  final Future<void> Function()? onLogoutDisposeHook;

  const NimvelloLogoutHook({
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

class NimvelloLifecycleRegistry extends GetxService {
  final List<NimvelloLogoutAware> _logoutAware = [];

  void register(NimvelloLogoutAware service) {
    if (!_logoutAware.contains(service)) {
      _logoutAware.add(service);
    }
  }

  void unregister(NimvelloLogoutAware service) {
    _logoutAware.remove(service);
  }

  Future<void> beforeLogout() => _run((service) => service.beforeLogout());

  Future<void> afterLogoutNavigation() {
    return _run((service) => service.afterLogoutNavigation());
  }

  Future<void> onLogoutDispose() =>
      _run((service) => service.onLogoutDispose());

  Future<void> _run(
    Future<void> Function(NimvelloLogoutAware service) hook,
  ) async {
    for (final service in List<NimvelloLogoutAware>.from(_logoutAware)) {
      try {
        await hook(service);
      } catch (_) {
        // Logout hooks must not block local session teardown.
      }
    }
  }
}
