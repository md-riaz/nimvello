import 'dart:async';

import 'package:get/get.dart';

import 'boot_timer.dart';
import 'config_extension.dart';
import 'lifecycle.dart';
import 'scope.dart';

/// Implement this to package a self-contained Nimvello extension (an official
/// `nimvello_*` package or your own). Register it via `Nimvello.boot(plugins: [...])`;
/// [register] runs after core services are built, so the plugin can add its own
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
/// so plugins never touch GetX or the facade while they register.
class NimvelloContext {
  final dynamic config;

  /// Every plugin given to the boot, also the ones that register later. For a
  /// plugin that works with others of a kind, such as notifications with its
  /// adapters.
  final List<NimvelloPlugin> plugins;
  final BootTimer? _timer;
  final String? _component;
  final NimvelloScope? _scope;

  /// `Nimvello.boot()` passes its [scope], so that nothing reaches GetX until
  /// every plugin has registered. Without one, as in a plugin's own test, the
  /// context reads and writes GetX directly.
  const NimvelloContext(
    this.config, {
    BootTimer? timer,
    String? component,
    NimvelloScope? scope,
    this.plugins = const [],
  }) : _timer = timer, // ignore: prefer_initializing_formals
       _component = component, // ignore: prefer_initializing_formals
       _scope = scope; // ignore: prefer_initializing_formals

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

  /// Register a permanent singleton. App code resolves it with `Get.find` or a
  /// facade once boot returns; a plugin resolves it with [find].
  void put<T>(T dependency) {
    final scope = _scope;
    if (scope == null) {
      Get.put<T>(dependency, permanent: true);
    } else {
      scope.put<T>(dependency);
    }
  }

  /// Register a lazy singleton, instantiated only when first resolved.
  void lazyPut<T>(T Function() builder) {
    final scope = _scope;
    if (scope == null) {
      Get.lazyPut<T>(builder, fenix: true);
    } else {
      scope.lazyPut<T>(builder);
    }
  }

  /// A framework service or one of an earlier plugin. Use this instead of
  /// `Get.find` in [NimvelloPlugin.register], where GetX holds none of them yet.
  T find<T>() {
    final scope = _scope;
    return scope == null ? Get.find<T>() : scope.find<T>();
  }

  bool isRegistered<T>() => _scope?.isRegistered<T>() ?? Get.isRegistered<T>();

  /// Runs [dispose] when a boot fails or on `Nimvello.reset()`, to close what
  /// the plugin opened. A `GetxService` that was [put] gets its `onClose`
  /// without this. Does nothing in a context without a scope.
  void onDispose(FutureOr<void> Function() dispose) =>
      _scope?.onDispose(dispose);

  /// Runs [stop] as soon as a boot is taken down, by a failure or by
  /// `Nimvello.reset()`, and before any [onDispose] function, whatever the order
  /// of the plugins. Use it to end work that uses what another plugin closes.
  /// See [NimvelloScope.onStop]. Does nothing in a context without a scope.
  void onStop(FutureOr<void> Function() stop) => _scope?.onStop(stop);

  /// Register a logout lifecycle participant.
  void onLogout(LogoutAware participant) =>
      find<LifecycleRegistry>().register(participant);

  /// Convenience: run [hook] during the beforeLogout phase. [id] names it, see
  /// [LogoutAware.id].
  void onBeforeLogout(String id, Future<void> Function() hook) =>
      onLogout(LogoutHook(id: id, onBeforeLogout: hook));

  /// Register what runs on sign-in, see [SessionHook].
  void onSession(SessionHook hook) =>
      find<LifecycleRegistry>().addSessionHook(hook);

  /// Retrieve a typed config extension the app registered on [NimvelloConfig].
  T? configExtension<T extends NimvelloConfigExtension>() =>
      config.extension<T>();
}
