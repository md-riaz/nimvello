import 'dart:async';

import 'package:dio/dio.dart';
import 'package:get/get.dart' hide FormData, MultipartFile, Response;
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'connectivity_service.dart';
import 'connectivity_source.dart';
import 'offline_first_repository.dart';
import 'offline_queue_interceptor.dart';
import 'offline_request.dart';
import 'offline_request_queue.dart';
import 'replay.dart';

/// The first official Nimvello plugin: connectivity awareness plus an offline
/// write queue that replays automatically on reconnect.
///
/// ```dart
/// await Nimvello.boot(
///   config: myConfig,
///   plugins: [NimvelloOfflinePlugin()],
/// );
/// ```
class NimvelloOfflinePlugin extends NimvelloPlugin {
  final ConnectivitySource source;

  /// Additional request paths to never queue, merged with the auth driver's
  /// [HttpAuth.endpoints], which are always excluded regardless of this set.
  final Set<String> excludedPaths;

  /// Optional additional predicate for excluding requests from the queue.
  /// Return `false` to skip queuing a given request.
  final bool Function(RequestOptions options)? shouldQueue;

  /// Called when the server refuses a queued write for good, for example with a
  /// 422. The write is dropped, so tell the user:
  ///
  /// ```dart
  /// onRejected: (request, error) => Nimvello.feedback.error(error.toFailure().message),
  /// ```
  final void Function(OfflineRequest request, ApiException error)? onRejected;

  /// Paths that are queued although they are sent with `userScoped: false`,
  /// which are left out otherwise. Their body is stored as plain text, so never
  /// add one that carries a password or a token.
  final Set<String> unscopedPathsToQueue;

  /// The header that names each write, so that the server applies it only once,
  /// or `null` to send none. See [OfflineRequestQueue.idempotencyHeader].
  final String? idempotencyHeader;

  NimvelloOfflinePlugin({
    ConnectivitySource? source,
    this.excludedPaths = const {},
    this.shouldQueue,
    this.onRejected,
    this.unscopedPathsToQueue = const {},
    this.idempotencyHeader = defaultIdempotencyHeader,
  }) : source = source ?? ConnectivityPlusSource();

  @override
  String get name => 'nimvello_offline';

  @override
  Future<void> register(NimvelloContext context) async {
    // Asking the platform can wait: until then the app counts as online, and
    // a write that cannot be sent is queued anyway.
    final connectivity = ConnectivityService(source);
    context.put<ConnectivityService>(connectivity);

    final session = context.isRegistered<AuthService>()
        ? context.find<AuthService>()
        : null;
    final queue = await OfflineRequestQueue(
      storage: context.find<NimvelloStorage>(),
      api: context.find<ApiHttpClient>(),
      auth: session,
      onRejected: onRejected,
      idempotencyHeader: idempotencyHeader,
      isOnline: () => connectivity.isOnline.value,
    ).load();
    context.put<OfflineRequestQueue>(queue);

    final Set<String> authPaths;
    if (session != null) {
      authPaths = session.driver.http?.endpoints ?? const {};
    } else {
      final AuthConfig auth = context.config.auth;
      authPaths = {auth.loginEndpoint, auth.logoutEndpoint, auth.meEndpoint};
    }
    context.find<ApiHttpClient>().addInterceptor(
      OfflineQueueInterceptor(
        queue,
        excludedPaths: {...authPaths, ...excludedPaths},
        shouldQueue: shouldQueue,
        unscopedPathsToQueue: unscopedPathsToQueue,
      ),
    );

    connectivity.onOnline(() => queue.flush());

    context.onBeforeLogout(name, () async {
      // Nobody chose to leave when the session expired.
      await (session?.sessionExpired ?? false
          ? queue.keepForNextLogin()
          : queue.clear());
    });

    if (session != null) {
      // A login, or `me()` when it loads the id that the login didn't have. An
      // app that changes `currentUser` itself says nothing about the token.
      var owner = queue.currentOwner;
      everAll([session.state, session.currentUser], (_) {
        if (session.currentUser.value == null) owner = null;
        if (!session.check || queue.currentOwner == owner) return;
        owner = queue.currentOwner;
        unawaited(
          connectivity.isOnline.value
              ? queue.flushAfterLogin()
              : queue.dropOtherUsers(),
        );
      });
    }
  }

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {
    final connectivity = context.find<ConnectivityService>();
    final queue = context.find<OfflineRequestQueue>();
    try {
      await connectivity.init();
    } finally {
      // Replay anything persisted from a previous session if we're already
      // online, rather than waiting for a connectivity cycle. A failed check
      // counts as online.
      if (connectivity.isOnline.value && queue.pending.isNotEmpty) {
        unawaited(queue.flush());
      }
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

  static OfflineRequestQueue get queue => Get.find<OfflineRequestQueue>();

  /// Builds a [OfflineFirstRepository] over [table], resolving the
  /// registered [OfflineRequestQueue] and [ConnectivityService] from GetX.
  /// Requires both NimvelloOfflinePlugin and NimvelloDbPlugin to have booted.
  static OfflineFirstRepository<T, ID> offlineFirst<T, ID>({
    required DbTable<T, ID> table,
    required String endpoint,
  }) {
    return OfflineFirstRepository<T, ID>(
      table: table,
      queue: queue,
      connectivity: connectivity,
      endpoint: endpoint,
    );
  }
}
