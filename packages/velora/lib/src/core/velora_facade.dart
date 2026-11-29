import 'package:get/get.dart';

import '../auth/auth_service.dart';
import '../auth/auth_user.dart';
import '../auth/logout_coordinator.dart';
import '../config/velora_config.dart';
import '../features/feature_service.dart';
import '../feedback/feedback_presenter.dart';
import '../http/velora_api_interceptor.dart';
import '../http/velora_api_service.dart';
import '../media/velora_media_service.dart';

import '../notifications/notification_remote_datasource.dart';
import '../notifications/notification_repository.dart';
import '../notifications/notification_service.dart';
import '../notifications/velora_notify.dart';

import 'package:velora_notifications/velora_notifications.dart';

import '../permissions/permission_service.dart';
import '../routing/velora_nav.dart';
import '../routing/velora_route_guard.dart';
import '../storage/velora_storage_service.dart';
import '../storage/in_memory_storage.dart';
import '../validation/velora_validator.dart';
import 'velora_lifecycle.dart';
import 'velora_plugin.dart';

class Velora {
  static late VeloraConfig config;

  /// Whether [boot] (or [testBoot]) has been called and not subsequently reset.
  static bool get isBooted => Get.isRegistered<VeloraConfig>();

  static final List<VeloraPlugin> _plugins = [];

  /// Plugins registered during the last [boot] call, in registration order.
  static List<VeloraPlugin> get plugins => List.unmodifiable(_plugins);

  /// Look up a registered plugin by its concrete type, e.g.
  /// `Velora.plugin<OfflinePlugin>()`. Returns null if not registered.
  static T? plugin<T extends VeloraPlugin>() {
    for (final p in _plugins) {
      if (p is T) return p;
    }
    return null;
  }

  static VeloraApiService get api => Get.find<VeloraApiService>();
  static AuthService get auth => Get.find<AuthService>();
  static LogoutCoordinator get logoutCoordinator =>
      Get.find<LogoutCoordinator>();
  static VeloraNotify get notify => Get.find<VeloraNotify>();
  static VeloraStorageService get storage => Get.find<VeloraStorageService>();
  static VeloraNav get nav => Get.find<VeloraNav>();
  static FeedbackPresenter get feedback => Get.isRegistered<FeedbackPresenter>()
      ? Get.find<FeedbackPresenter>()
      : const NoopFeedbackPresenter();
  static PermissionService get permission => Get.find<PermissionService>();
  static FeatureService get feature => Get.find<FeatureService>();
  static VeloraMediaService get media => Get.find<VeloraMediaService>();
  static const VeloraValidator validator = VeloraValidator();

  /// The currently authenticated user, or null when no session is active.
  static VeloraUser? get user => auth.currentUser.value;

  /// Returns the current user cast to your own model type.
  ///
  /// ```dart
  /// final user = Velora.userAs<AppUser>();
  /// ```
  static T? userAs<T extends VeloraUser>() => auth.userAs<T>();

  static Future<VeloraUser> login(Map<String, dynamic> credentials) =>
      auth.login(credentials);

  static Future<void> logout() => auth.logout();

  // ---------------------------------------------------------------------------
  // Route guard shorthands — use directly in GetPage.middlewares:
  //
  //   GetPage(name: '/home',  page: () => HomePage(),  middlewares: Velora.authOnly)
  //   GetPage(name: '/login', page: () => LoginPage(), middlewares: Velora.guestOnly)
  // ---------------------------------------------------------------------------

  /// Requires the user to be authenticated; redirects to login otherwise.
  static List<GetMiddleware> get authOnly => [
    VeloraMiddleware(guards: const [VeloraAuthGuard()]),
  ];

  /// Requires the user to be a guest; redirects to [authenticatedRoute] otherwise.
  static List<GetMiddleware> guestOnly({String authenticatedRoute = '/'}) => [
    VeloraMiddleware(
      guards: [VeloraGuestGuard(authenticatedRoute: authenticatedRoute)],
    ),
  ];

  /// Wrap arbitrary guards into a middleware list.
  static List<GetMiddleware> guard(List<VeloraRouteGuard> guards) => [
    VeloraMiddleware(guards: guards),
  ];

  // ---------------------------------------------------------------------------

  /// Boots isolated services for tests without platform storage channels.
  static Future<void> testBoot({
    VeloraConfig? config,
    VeloraStorageService? storage,
    FeedbackPresenter? feedback,
    List<VeloraPlugin> plugins = const [],
  }) async {
    await reset();
    Get.testMode = true;
    await boot(
      config:
          config ??
          const VeloraConfig(
            appName: 'Test',
            apiBaseUrl: 'http://localhost',
            notifications: VeloraNotificationConfig(enabled: false),
          ),
      feedback: feedback ?? const NoopFeedbackPresenter(),
      plugins: plugins,
      storage: storage ?? InMemoryStorage(),
    );
  }

  static Future<void> reset() async {
    Get.reset();
    _plugins.clear();
  }

  static Future<void> boot({
    required VeloraConfig config,
    VeloraStorageService? storage,

    FeedbackPresenter? feedback,

    /// HTTP interceptors applied (in order) after the built-in auth injector.
    List<VeloraApiInterceptor> interceptors = const [],

    /// Custom push adapter. Pass an [FcmPushAdapter] (with your Firebase
    /// closures) or any other [PushAdapter] implementation. Defaults to
    /// [NoopPushAdapter] when omitted.
    PushAdapter? pushAdapter,

    /// Custom local-notification adapter. Pass a real adapter such as
    /// [VeloraLocalNotificationsAdapter] from the `velora_local_notifications`
    /// package (or any other [LocalNotificationAdapter] implementation).
    /// Defaults to [InMemoryLocalNotificationAdapter] when omitted.
    LocalNotificationAdapter? localAdapter,

    /// Optional handler invoked when a notification is tapped, so the app owns
    /// navigation instead of the notification service. When omitted, the
    /// service falls back to the routes in [VeloraNotificationConfig].
    NotificationTapHandler? onNotificationTap,

    /// Official/third-party extensions to self-wire after core services are
    /// registered. Each plugin can add its own services, HTTP interceptors,
    /// and logout lifecycle hooks via the [VeloraContext] it receives.
    List<VeloraPlugin> plugins = const [],
  }) async {
    _plugins.clear();
    Velora.config = config;

    if (Get.isRegistered<FeedbackPresenter>()) {
      await Get.delete<FeedbackPresenter>(force: true);
    }
    if (feedback != null) Get.put<FeedbackPresenter>(feedback, permanent: true);

    // Also register VeloraConfig in GetX so guards can find it.
    Get.put<VeloraConfig>(config, permanent: true);

    storage ??= await VeloraStorageService(
      tokenKey: config.auth.tokenStorageKey,
    ).init();
    Get.put<VeloraStorageService>(storage, permanent: true);

    final api = VeloraApiService(
      config: config,
      storage: storage,
      interceptors: interceptors,
    );
    Get.put<VeloraApiService>(api, permanent: true);

    final lifecycle = VeloraLifecycleRegistry();
    Get.put<VeloraLifecycleRegistry>(lifecycle, permanent: true);

    final auth = await AuthService(
      api: api,
      storage: storage,
      config: config.auth,
      onLoginSuccess: (user) async {
        // Resolve dependents lazily via Get.find so this hook is unaffected
        // by construction order in boot() (feature/notify are registered
        // after auth below).
        if (Get.isRegistered<FeatureService>()) {
          Get.find<FeatureService>().syncFromUserFeatures(user.features);
        }

        final n = config.notifications;
        if (n.enabled &&
            n.requestPermissionAfterLogin &&
            Get.isRegistered<NotificationService>()) {
          try {
            await Get.find<NotificationService>().initForUser();
          } catch (_) {
            // Notification init failure must not block/fail the primary login flow.
          }
        }
      },
    ).init();
    Get.put<AuthService>(auth, permanent: true);

    final nav = VeloraNav();
    Get.put<VeloraNav>(nav, permanent: true);

    final logoutCoordinator = LogoutCoordinator(
      lifecycle: lifecycle,
      auth: auth,
      nav: nav,
      logoutRedirectRoute: config.auth.logoutRedirectRoute,
    );
    Get.put<LogoutCoordinator>(logoutCoordinator, permanent: true);
    auth.attachLogoutCoordinator(logoutCoordinator);

    final permission = PermissionService(
      auth: auth,
      permissionResolver: config.auth.permissionResolver,
    );
    Get.put<PermissionService>(permission, permanent: true);

    final feature = FeatureService(permissionCheck: permission.can);
    Get.put<FeatureService>(feature, permanent: true);
    lifecycle.register(feature);

    final notificationRemote = NotificationRemoteDataSource(
      api: api,
      config: config.notifications,
    );
    Get.put<NotificationRemoteDataSource>(notificationRemote, permanent: true);

    final notificationRepository = NotificationRepositoryImpl(
      notificationRemote,
    );
    Get.put<NotificationRepository>(notificationRepository, permanent: true);

    final resolvedPushAdapter = pushAdapter ?? NoopPushAdapter();
    final resolvedLocalAdapter =
        localAdapter ?? InMemoryLocalNotificationAdapter();

    final notify = VeloraNotify(
      repository: notificationRepository,
      pushAdapter: resolvedPushAdapter,
      localAdapter: resolvedLocalAdapter,
      onNotificationTap: onNotificationTap,
      auth: auth,
      feature: feature,
      permission: permission,
      nav: nav,
      config: config.notifications,
    );
    Get.put<VeloraNotify>(notify, permanent: true);
    Get.put<NotificationService>(notify, permanent: true);
    if (auth.check && auth.currentUser.value != null) {
      feature.syncFromUserFeatures(auth.currentUser.value!.features);
    }
    if (auth.check &&
        config.notifications.enabled &&
        config.notifications.requestPermissionAfterLogin) {
      try {
        await notify.initForUser();
      } catch (_) {
        // A boot-time notification failure must not leave the locator
        // partially initialized.
      }
    }

    lifecycle.register(
      VeloraLogoutHook(
        onBeforeLogout: () async {
          await _disposeNotificationsForLogout();
          await _cancelUserScopedRequestsForLogout();
        },
      ),
    );

    Get.put<VeloraMediaService>(VeloraMediaService(), permanent: true);

    final ctx = VeloraContext(config);
    for (final p in plugins) {
      if (_plugins.any((existing) => existing.name == p.name)) {
        throw ArgumentError(
          'Plugin with name "${p.name}" is already registered.',
        );
      }
      await p.register(ctx);
      _plugins.add(p);
    }
  }
}

Future<void> _disposeNotificationsForLogout() async {
  if (!Get.isRegistered<NotificationService>()) return;

  try {
    await Get.find<NotificationService>().disposeForUser();
  } catch (_) {
    // Notification runtime may be absent or partly initialized.
  }
}

Future<void> _cancelUserScopedRequestsForLogout() async {
  if (Get.isRegistered<VeloraApiService>()) {
    Get.find<VeloraApiService>().cancelUserScope();
  }
}
