import 'package:get/get.dart';

import 'boot_timer.dart';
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

  /// Wire the plugin's dependencies into the running app. The app waits for
  /// this before its first frame, so only do what that frame needs.
  Future<void> register(NimvelloContext context);

  /// Work that can wait until the app is on screen: platform channels, the
  /// network, anything slow. `Nimvello.boot()` calls it once, after the first
  /// frame, for all plugins at the same time, and nothing waits for it except
  /// `Nimvello.ready`. An error is reported to the boot's `BootObserver` and
  /// does not reach the app. `Nimvello.testBoot()` calls it before it returns.
  Future<void> afterFirstFrame(NimvelloContext context) async {}
}

/// The surface a [NimvelloPlugin] uses to wire itself into the composition root,
/// so plugins never touch GetX or the facade directly.
class NimvelloContext {
  final dynamic config;
  final BootTimer? _timer;
  final String? _component;
  final void Function(void Function() undo)? _onRegister;

  /// Types whose [lazyPut] builder stayed behind after an undo.
  static final Set<Type> _undone = {};

  /// [onRegister] receives, for each dependency that [put] or [lazyPut] newly
  /// registers, a callback that removes it again. `Nimvello.boot()` runs them
  /// when it fails.
  const NimvelloContext(
    this.config, {
    BootTimer? timer,
    String? component,
    void Function(void Function() undo)? onRegister,
  }) : _timer = timer, // ignore: prefer_initializing_formals
       _component = component, // ignore: prefer_initializing_formals
       _onRegister = onRegister; // ignore: prefer_initializing_formals

  /// Runs [body] and, when the app passed a `BootTimer` to `Nimvello.boot()`,
  /// records it as a step inside this plugin's own boot measurement.
  ///
  /// [step] must be a constant name such as `open_queue`, never a value from
  /// configuration or user data.
  Future<T> measure<T>(String step, Future<T> Function() body) {
    final timer = _timer;
    if (timer == null) return body();
    return timer.measure(
      step,
      body,
      phase: BootPhase.plugin,
      parent: _component,
    );
  }

  /// Register a permanent singleton, resolvable elsewhere via Get.find / a facade.
  void put<T>(T dependency) {
    _recordUndo<T>();
    Get.put<T>(dependency, permanent: true);
  }

  /// Register a lazy singleton, instantiated only when first resolved.
  void lazyPut<T>(T Function() builder) {
    _recordUndo<T>();
    Get.lazyPut<T>(builder, fenix: true);
  }

  void _recordUndo<T>() {
    final record = _onRegister;
    if (record == null || (Get.isRegistered<T>() && !_undone.remove(T))) return;
    record(() {
      Get.delete<T>(force: true);
      if (!Get.isRegistered<T>()) return;
      // GetX keeps a lazy builder after a delete. Let the next one replace it.
      GetInstance().markAsDirty<T>();
      _undone.add(T);
    });
  }

  T find<T>() => Get.find<T>();
  bool isRegistered<T>() => Get.isRegistered<T>();

  /// Register a logout lifecycle participant.
  void onLogout(LogoutAware participant) =>
      find<LifecycleRegistry>().register(participant);

  /// Convenience: run [hook] during the beforeLogout phase. [id] names it, see
  /// [LogoutAware.id].
  void onBeforeLogout(String id, Future<void> Function() hook) =>
      onLogout(LogoutHook(id: id, onBeforeLogout: hook));

  /// Retrieve a typed config extension the app registered on [NimvelloConfig].
  T? configExtension<T extends NimvelloConfigExtension>() =>
      config.extension<T>();
}
