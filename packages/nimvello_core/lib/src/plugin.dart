import 'package:get/get.dart';

import 'config_extension.dart';
import 'lifecycle.dart';

/// Implement this to package a self-contained Nimvello extension (an official
/// `nimvello_*` package or your own). Register it via `Nimvello.boot(plugins: [...])`;
/// [register] runs after core services are wired, so the plugin can add its own
/// services, HTTP interceptors, and logout hooks.
abstract class NimvelloPlugin {
  const NimvelloPlugin();

  /// Stable, unique identifier, e.g. 'nimvello_offline'. Used for introspection.
  String get name;

  /// Wire the plugin's dependencies into the running app.
  Future<void> register(NimvelloContext context);
}

/// The surface a [NimvelloPlugin] uses to wire itself into the composition root,
/// so plugins never touch GetX or the facade directly.
class NimvelloContext {
  final dynamic config;
  const NimvelloContext(this.config);

  /// Register a permanent singleton, resolvable elsewhere via Get.find / a facade.
  void put<T>(T dependency) => Get.put<T>(dependency, permanent: true);

  /// Register a lazy singleton, instantiated only when first resolved.
  void lazyPut<T>(T Function() builder) => Get.lazyPut<T>(builder, fenix: true);

  T find<T>() => Get.find<T>();
  bool isRegistered<T>() => Get.isRegistered<T>();

  /// Register a logout lifecycle participant.
  void onLogout(LogoutAware participant) =>
      find<LifecycleRegistry>().register(participant);

  /// Convenience: run [hook] during the beforeLogout phase.
  void onBeforeLogout(Future<void> Function() hook) =>
      onLogout(LogoutHook(onBeforeLogout: hook));

  /// Retrieve a typed config extension the app registered on [NimvelloConfig].
  T? configExtension<T extends NimvelloConfigExtension>() =>
      config.extension<T>();
}
