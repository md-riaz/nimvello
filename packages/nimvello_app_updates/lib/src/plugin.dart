import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'app_updates.dart';
import 'store_updates.dart';

/// Registers the app's [AppUpdates], which [NimvelloAppUpdates.updates]
/// returns.
///
/// ```dart
/// await Nimvello.boot(
///   config: config,
///   plugins: [
///     NimvelloAppUpdatesPlugin(
///       androidPackageName: 'com.example.app',
///       microsoftProductId: 'YOUR_STORE_PRODUCT_ID',
///     ),
///   ],
/// );
/// ```
class NimvelloAppUpdatesPlugin extends NimvelloPlugin {
  NimvelloAppUpdatesPlugin({
    this.androidPackageName,
    this.microsoftProductId,
    this.shouldDefer,
    this.markerStore,
    this.updates,
  });

  /// See [StoreAppUpdates.official].
  final String? androidPackageName;
  final String? microsoftProductId;
  final bool Function()? shouldDefer;
  final UpdateMarkerStore? markerStore;

  /// Replaces the [StoreAppUpdates] built from the other arguments, which tests
  /// do with a `FakeAppUpdates`.
  final AppUpdates? updates;

  @override
  String get name => 'nimvello_app_updates';

  @override
  Future<void> register(NimvelloContext context) async {
    if (updates case final replacement?) {
      context.put<AppUpdates>(replacement);
      return;
    }
    final official = StoreAppUpdates.official(
      androidPackageName: androidPackageName,
      microsoftProductId: microsoftProductId,
      shouldDefer: shouldDefer,
      markerStore: markerStore,
    );
    context.put<AppUpdates>(official);
    context.onDispose(official.dispose);
  }
}

/// Package-level facade for what [NimvelloAppUpdatesPlugin] registers.
class NimvelloAppUpdates {
  const NimvelloAppUpdates._();

  static AppUpdates get updates => Get.find<AppUpdates>();
}
