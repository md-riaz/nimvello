import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'adapters/local_notification_adapter.dart';
import 'adapters/noop_local_notification_adapter.dart';
import 'adapters/noop_push_adapter.dart';
import 'adapters/push_adapter.dart';
import 'notification_config.dart';
import 'notification_remote_datasource.dart';
import 'notification_repository.dart';
import 'notification_service.dart';
import 'notify.dart';

/// Adds notifications to the app. [NimvelloNotifications.notify] returns the
/// service.
///
/// ```dart
/// await Nimvello.boot(
///   config: config,
///   plugins: [
///     NimvelloNotificationsPlugin(onTap: openNotification),
///     FcmAdapter(),
///   ],
/// );
/// ```
///
/// The service starts after the first frame, starts for the user at sign-in and
/// stops in the logout hook `nimvello.notifications`. Adapters are the other
/// plugins of the boot that are a [PushAdapter] or a
/// [LocalNotificationAdapter], wherever they are in the list.
class NimvelloNotificationsPlugin extends NimvelloPlugin {
  NimvelloNotificationsPlugin({
    this.config = const NotificationConfig(),
    this.onTap,
    this.pushAdapter,
    this.localAdapter,
    this.service,
  });

  /// Endpoints, routes and what happens at startup and login.
  final NotificationConfig config;

  /// Handles a tapped notification, so that the app owns navigation. Without it
  /// the service opens the routes in [config].
  final NotificationTapHandler? onTap;

  /// The push adapter, for one that isn't a plugin. Defaults to the first
  /// plugin that is a [PushAdapter], else to [NoopPushAdapter].
  final PushAdapter? pushAdapter;

  /// The local-notification adapter, for one that isn't a plugin. Defaults to
  /// the first plugin that is a [LocalNotificationAdapter], else to
  /// [NoopLocalNotificationAdapter].
  final LocalNotificationAdapter? localAdapter;

  /// Replaces the built-in [NimvelloNotify], which tests do with a
  /// `FakeNotificationService`. A replacement brings its own adapters, server
  /// calls and tap routing: [onTap] and the adapters are for the built-in one.
  final NotificationService? service;

  NotificationService? _service;

  @override
  String get name => 'nimvello_notifications';

  @override
  Future<void> register(NimvelloContext context) async {
    final api = context.find<ApiClient>();
    final remote = NotificationRemoteDataSource(api: api, config: config);
    context.put<NotificationRemoteDataSource>(remote);
    final repository = NotificationRepositoryImpl(remote);
    context.put<NotificationRepository>(repository);

    final auth = context.find<AuthService>();
    final service = _service =
        this.service ??
        NimvelloNotify(
          repository: repository,
          pushAdapter:
              pushAdapter ??
              context.plugins.whereType<PushAdapter>().firstOrNull ??
              NoopPushAdapter(),
          localAdapter:
              localAdapter ??
              context.plugins
                  .whereType<LocalNotificationAdapter>()
                  .firstOrNull ??
              const NoopLocalNotificationAdapter(),
          onNotificationTap: onTap,
          auth: auth,
          feature: context.find<FeatureCheck>(),
          permission: context.find<PermissionService>(),
          nav: context.find<NimvelloNav>(),
          config: config,
        );
    context.onDispose(service.abandon);
    context.put<NotificationService>(service);

    context.onSession(
      SessionHook(
        onSignIn: () async {
          if (!config.enabled) return;
          await _reported(
            'while starting',
            () =>
                service.initForUser(prompt: config.requestPermissionAfterLogin),
          );
        },
        onForgetUser: service.forgetUser,
      ),
    );
    // Catches, so that only a replacement that throws is reported and the
    // logout goes on as clean.
    context.onBeforeLogout(
      'nimvello.notifications',
      () => _reported('while stopping at logout', service.disposeForUser),
    );
  }

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {
    final service = _service!;
    if (!config.enabled) return;
    // Also false while a logout runs. A guest's taps and presses, and the one
    // that launched the app, need no user.
    if (!context.find<AuthService>().check) return service.initLocal();
    await service.initForUser(prompt: config.requestPermissionAfterLogin);
  }

  /// Hands what a replacement service throws to `FlutterError.onError`, where an
  /// app collects its errors. It must not fail a login or a logout.
  static Future<void> _reported(
    String context,
    Future<void> Function() body,
  ) async {
    try {
      await body();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'nimvello notifications',
          context: ErrorDescription(context),
        ),
      );
    }
  }
}

/// Package-level facade for the service [NimvelloNotificationsPlugin]
/// registers.
class NimvelloNotifications {
  const NimvelloNotifications._();

  static NotificationService get notify => Get.find<NotificationService>();
}
