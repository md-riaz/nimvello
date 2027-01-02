import 'dart:async';

import 'package:get/get.dart' hide FormData, MultipartFile, Response;
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'connectivity_service.dart';
import 'connectivity_source.dart';
import 'offline_first_repository.dart';
import 'outbox.dart';

/// The first official Nimvello plugin: connectivity awareness plus an [Outbox]
/// that sends stored writes when there is a connection.
///
/// It needs `NimvelloDbPlugin`, in whose database the outbox is.
///
/// ```dart
/// await Nimvello.boot(
///   config: myConfig,
///   plugins: [NimvelloDbPlugin(), NimvelloOfflinePlugin()],
/// );
/// ```
class NimvelloOfflinePlugin extends NimvelloPlugin {
  final ConnectivitySource source;

  /// The header that names each write, so that the server applies it only once,
  /// or `null` to send none. See [Outbox.idempotencyHeader].
  final String? idempotencyHeader;

  NimvelloOfflinePlugin({
    ConnectivitySource? source,
    this.idempotencyHeader = 'Idempotency-Key',
  }) : source = source ?? ConnectivityPlusSource();

  @override
  String get name => 'nimvello_offline';

  @override
  Future<void> register(NimvelloContext context) async {
    // Asking the platform can wait: until then the app counts as online, and
    // a write that cannot be sent stays in the outbox anyway.
    final connectivity = ConnectivityService(source);
    context.put<ConnectivityService>(connectivity);

    final outbox = Outbox(
      // Resolved with the first use: the plugins register in any order.
      database: () => context.find<AppDatabase>(),
      api: context.find<ApiClient>(),
      auth: context.isRegistered<AuthService>()
          ? context.find<AuthService>()
          : null,
      storage: context.find<NimvelloStorage>(),
      idempotencyHeader: idempotencyHeader,
      isOnline: () => connectivity.isOnline.value,
    );
    context.put<Outbox>(outbox);
    context.onStop(outbox.stop);

    connectivity.onOnline(() => outbox.flush());
    context.onBeforeLogout(name, outbox.clearForLogout);
  }

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {
    final connectivity = context.find<ConnectivityService>();
    final outbox = context.find<Outbox>();
    try {
      await connectivity.init();
    } finally {
      // Send what an earlier run left, without waiting for a connectivity
      // cycle. A failed check counts as online. Without a connection the
      // database stays closed until something uses the outbox.
      if (connectivity.isOnline.value) unawaited(outbox.flush());
    }
  }
}

/// Package-level facade for the services [NimvelloOfflinePlugin] registers.
/// Kept out of core `Nimvello` so the framework stays agnostic of this plugin.
class NimvelloOffline {
  const NimvelloOffline._();

  static ConnectivityService get connectivity =>
      Get.find<ConnectivityService>();

  static bool get isOnline => connectivity.isOnline.value;

  static Outbox get outbox => Get.find<Outbox>();

  /// Builds a [OfflineFirstRepository] over [table], resolving the
  /// registered [Outbox] and [ConnectivityService] from GetX.
  /// Requires both NimvelloOfflinePlugin and NimvelloDbPlugin to have booted.
  static OfflineFirstRepository<T, ID> offlineFirst<T, ID>({
    required DbTable<T, ID> table,
    required String endpoint,
  }) {
    return OfflineFirstRepository<T, ID>(
      table: table,
      outbox: outbox,
      connectivity: connectivity,
      endpoint: endpoint,
    );
  }
}
