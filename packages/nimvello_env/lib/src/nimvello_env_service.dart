import 'package:get/get.dart';

import 'nimvello_env.dart';
import 'nimvello_environment.dart';

/// A thin `GetxService` wrapper around [NimvelloEnv], for apps that want the
/// resolved environment available through DI/introspection (e.g.
/// `Get.find<NimvelloEnvService>()` from a widget test, or another plugin that
/// only knows how to reach dependencies through [NimvelloContext]).
///
/// This is **not** the primary way to read config — [NimvelloEnv]'s static
/// members work everywhere, including before `Nimvello.boot()` runs, and don't
/// require this service to be registered at all. Reach for
/// [NimvelloEnvService] only when a piece of code specifically needs its
/// environment/config lookups injected rather than reading `NimvelloEnv`
/// directly.
class NimvelloEnvService extends GetxService {
  /// The environment this service was resolved for. Set once at
  /// registration time (see [NimvelloEnvPlugin]); does not change afterward.
  final NimvelloEnvironment environment;

  NimvelloEnvService({required this.environment});

  /// Reads a raw value, exactly like [NimvelloEnv.get].
  String? get(String key, {String? fallback}) =>
      NimvelloEnv.get(key, fallback: fallback);

  /// Reads a required value, exactly like [NimvelloEnv.require].
  String require(String key) => NimvelloEnv.require(key);

  /// Whether [key] is present, exactly like [NimvelloEnv.has].
  bool has(String key) => NimvelloEnv.has(key);

  /// All currently loaded key/value pairs (unmodifiable), exactly like
  /// [NimvelloEnv.all].
  Map<String, String> get all => NimvelloEnv.all;
}
