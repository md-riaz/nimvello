import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import 'package:nimvello_core/nimvello_core.dart';

class NimvelloFeature {
  final String id;
  final String name;
  final String? permission;
  final List<NimvelloMenuItem> menuItems;
  final List<Future<void> Function()> disposers;
  final bool disposeOnLogout;

  const NimvelloFeature({
    required this.id,
    required this.name,
    this.permission,
    this.menuItems = const [],
    this.disposers = const [],
    this.disposeOnLogout = true,
  });
}

class NimvelloMenuItem {
  final String label;
  final String route;
  final String? permission;

  const NimvelloMenuItem({
    required this.label,
    required this.route,
    this.permission,
  });
}

class FeatureService extends GetxService
    with LogoutAwareDefaults
    implements FeatureCheck {
  final Map<String, NimvelloFeature> _registered = {};
  final RxSet<String> _enabled = <String>{}.obs;

  /// What the app enabled, and whether a logout keeps it.
  final Map<String, bool> _byApp = {};
  final Set<String> _byUser = {};
  final List<Future<void> Function()> _userScopeDisposers = [];
  final bool Function(String permission) permissionCheck;

  FeatureService({required this.permissionCheck});

  @override
  String get id => 'nimvello.features';

  void register(NimvelloFeature feature) {
    _registered[feature.id] = feature;
  }

  void registerAll(Iterable<NimvelloFeature> features) {
    for (final feature in features) {
      register(feature);
    }
  }

  void registerUserScopeDisposer(Future<void> Function() disposer) {
    _userScopeDisposers.add(disposer);
  }

  /// Enables a feature for the app, whatever the user's features are. A logout
  /// ends this too, unless [keepOnLogout] is set.
  void enable(String featureId, {bool keepOnLogout = false}) {
    _byApp[featureId] = keepOnLogout;
    _enabled.add(featureId);
  }

  /// Disables a feature until it is enabled again, or the next
  /// [syncFromUserFeatures] names it.
  void disable(String featureId) {
    _byApp.remove(featureId);
    _byUser.remove(featureId);
    _enabled.remove(featureId);
  }

  /// Replaces the features of the user. Those from [enable] stay.
  void syncFromUserFeatures(Iterable<String> features) {
    _byUser
      ..clear()
      ..addAll(features);
    _enabled.assignAll({..._byApp.keys, ..._byUser});
  }

  @override
  bool enabled(String featureId) => _enabled.contains(featureId);

  bool canAccess(String featureId) {
    final feature = _registered[featureId];
    if (feature == null || !enabled(featureId)) return false;
    final permission = feature.permission;
    return permission == null || permissionCheck(permission);
  }

  List<NimvelloMenuItem> get menuItems {
    return _registered.values
        .where((feature) => canAccess(feature.id))
        .expand((feature) => feature.menuItems)
        .where(
          (item) =>
              item.permission == null || permissionCheck(item.permission!),
        )
        .toList(growable: false);
  }

  /// Ends the user's features in memory, like a logout, but runs no disposer:
  /// those may delete stored data.
  void forgetUser() {
    _byUser.clear();
    _byApp.removeWhere((_, keepOnLogout) => !keepOnLogout);
    _enabled.assignAll(_byApp.keys);
  }

  Future<void> flushUserScope() async {
    final enabledScope = Set<String>.from(_enabled);
    forgetUser();

    await _dispose(_userScopeDisposers);
    _userScopeDisposers.clear();

    for (final featureId in enabledScope) {
      final feature = _registered[featureId];
      if (feature != null && feature.disposeOnLogout) {
        await _dispose(feature.disposers);
      }
    }
  }

  @override
  Future<void> onLogoutDispose() => flushUserScope();

  Future<void> _dispose(Iterable<Future<void> Function()> disposers) async {
    for (final disposer in disposers) {
      try {
        await disposer().timeout(const Duration(seconds: 10));
      } catch (error) {
        // Feature teardown must not block local logout completion.
        debugPrint('A feature was not disposed: $error');
      }
    }
  }
}
