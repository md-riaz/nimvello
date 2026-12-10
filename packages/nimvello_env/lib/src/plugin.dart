import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/services.dart' show AssetBundle;
import 'package:nimvello_core/nimvello_core.dart';

import 'env.dart';
import 'service.dart';
import 'environment.dart';

/// An official Nimvello plugin that wires [NimvelloEnv] into the DI container
/// as a [EnvService], for code that needs environment/config lookups
/// injected rather than reaching for the static facade.
///
/// ```dart
/// await Nimvello.boot(
///   config: myConfig,
///   plugins: [NimvelloEnvPlugin()],
/// );
/// ```
///
/// ## `NimvelloEnv` is the primary API
///
/// In most apps you won't need this plugin at all: [NimvelloEnv.load] can (and
/// usually should) run directly in `main()`, *before* `Nimvello.boot()`, so its
/// values are available to build `NimvelloConfig` itself (e.g.
/// `apiBaseUrl: NimvelloEnv.require('API_BASE_URL')`). This plugin exists for
/// the narrower case of DI/introspection — e.g. resolving
/// `Get.find<EnvService>()` in a widget test, or handing environment
/// data to another plugin through [NimvelloContext] instead of a direct static
/// reach.
class NimvelloEnvPlugin extends NimvelloPlugin {
  /// Passed through to [NimvelloEnv.load] when [loadIfNeeded] triggers a load.
  final String? asset;

  /// Passed through to [NimvelloEnv.load] when [loadIfNeeded] triggers a load.
  final Environment? environment;

  /// Passed through to [NimvelloEnv.load] when [loadIfNeeded] triggers a load.
  /// Defaults to `rootBundle` (via [NimvelloEnv.load]'s own default). Mainly
  /// useful for injecting a fake bundle in tests.
  final AssetBundle? bundle;

  /// When true (the default), [register] calls [NimvelloEnv.load] if
  /// [NimvelloEnv.isLoaded] is still false — i.e. if nothing loaded it earlier
  /// in `main()`. Set to false if your app always loads explicitly before
  /// `Nimvello.boot()` and wants the plugin to be a pure DI registration.
  final bool loadIfNeeded;

  NimvelloEnvPlugin({
    this.asset,
    this.environment,
    this.bundle,
    this.loadIfNeeded = true,
  });

  @override
  String get name => 'nimvello_env';

  @override
  Future<void> register(NimvelloContext context) async {
    if (loadIfNeeded && !NimvelloEnv.isLoaded) {
      try {
        await NimvelloEnv.load(
          asset: asset,
          environment: environment,
          bundle: bundle,
        );
      } catch (error) {
        // Don't crash app boot over missing/misconfigured .env assets --
        // config that depends on a key the developer forgot to bundle will
        // surface loudly at the call site instead (NimvelloEnv.require
        // throws a clear StateError).
        if (kDebugMode) {
          debugPrint('NimvelloEnvPlugin: failed to load .env assets: $error');
        }
      }
    }

    context.put<EnvService>(
      EnvService(environment: environment ?? NimvelloEnv.current),
    );
  }
}
