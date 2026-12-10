import 'package:get/get.dart';

import 'env.dart';
import 'environment.dart';

/// A thin `GetxService` wrapper around [NimvelloEnv], for apps that want the
/// resolved environment available through DI/introspection (e.g.
/// `Get.find<EnvService>()` from a widget test, or another plugin that
/// only knows how to reach dependencies through [NimvelloContext]).
///
/// This is **not** the primary way to read config — [NimvelloEnv]'s static
/// members work everywhere, including before `Nimvello.boot()` runs, and don't
/// require this service to be registered at all. Reach for
/// [EnvService] only when a piece of code specifically needs its
/// environment/config lookups injected rather than reading `NimvelloEnv`
/// directly.
class EnvService extends GetxService {
  /// The environment this service was resolved for. Set once at
  /// registration time (see [NimvelloEnvPlugin]); does not change afterward.
  final Environment environment;

  EnvService({required this.environment});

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

typedef NimvelloEnvService = EnvService;
