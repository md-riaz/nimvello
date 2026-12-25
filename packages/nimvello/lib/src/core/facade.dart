import 'package:flutter/widgets.dart' show Locale, debugPrint;
import 'package:get/get.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_media/nimvello_media.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

import '../auth/logout_coordinator.dart';
import '../config/config.dart';
import '../features/feature_service.dart';
import '../feedback/feedback_presenter.dart';
import '../http/api_service.dart';
import '../localization/localization.dart';
import '../notifications/notification_remote_datasource.dart';
import '../notifications/notification_repository.dart';
import '../notifications/notification_service.dart';
import '../notifications/notify.dart';

import 'package:nimvello_notifications/nimvello_notifications.dart';

import '../permissions/permission_service.dart';
import '../routing/nav.dart';
import '../routing/route_guard.dart';

import 'package:nimvello_storage/nimvello_storage.dart';

import '../validation/validator.dart';
import 'plugin.dart';

class Nimvello {
  static late NimvelloConfig config;

  /// Whether [boot] (or [testBoot]) has been called and not subsequently reset.
  static bool get isBooted => Get.isRegistered<NimvelloConfig>();

  static final List<NimvelloPlugin> _plugins = [];

  /// Plugins registered during the last [boot] call, in registration order.
  static List<NimvelloPlugin> get plugins => List.unmodifiable(_plugins);

  /// Look up a registered plugin by its concrete type, e.g.
  /// `Nimvello.plugin<OfflinePlugin>()`. Returns null if not registered.
  static T? plugin<T extends NimvelloPlugin>() {
    for (final p in _plugins) {
      if (p is T) return p;
    }
    return null;
  }

  /// Startup timings of the last [boot], or null when it ran without a
  /// [BootTimer]. Also set when that boot failed.
  static BootReport? get bootReport => _bootReport;
  static BootReport? _bootReport;

  static NimvelloApiService get api => Get.find<NimvelloApiService>();
  static AuthService get auth => Get.find<AuthService>();
  static LogoutCoordinator get logoutCoordinator =>
      Get.find<LogoutCoordinator>();
  static NimvelloNotify get notify => Get.find<NimvelloNotify>();
  static StorageService get storage => Get.find<StorageService>();
  static NimvelloNav get nav => Get.find<NimvelloNav>();
  static FeedbackPresenter get feedback => Get.isRegistered<FeedbackPresenter>()
      ? Get.find<FeedbackPresenter>()
      : const NoopFeedbackPresenter();
  static PermissionService get permission => Get.find<PermissionService>();
  static FeatureService get feature => Get.find<FeatureService>();
  static MediaService get media => Get.find<MediaService>();
  static const NimvelloValidator validator = NimvelloValidator();

  /// The currently authenticated user, or null when no session is active.
  static Authenticatable? get user => auth.currentUser.value;

  /// Returns the current user cast to your own model type.
  ///
  /// ```dart
  /// final user = Nimvello.userAs<AppUser>();
  /// ```
  static T? userAs<T extends Authenticatable>() => auth.userAs<T>();

  static Future<Authenticatable> login(Object credentials) =>
      auth.login(credentials);

  static Future<void> logout() => auth.logout();

  static const _localeKey = 'nimvello.locale';
  static final _locale = Rxn<Locale>();

  /// The current locale, or null when [NimvelloConfig.locales] is empty.
  /// Reactive, so an `Obx` may read it.
  static Locale? get locale => _locale.value;

  /// [NimvelloConfig.locales] for `MaterialApp.supportedLocales`. Without any
  /// this is Flutter's own default.
  static List<Locale> get supportedLocales => config.locales.isEmpty
      ? const [Locale('en', 'US')]
      : config.locales.map(toLocale).toList();

  /// Switches the app to [locale], one of [NimvelloConfig.locales], and starts
  /// with it from then on.
  static Future<void> setLocale(String locale) async {
    if (!config.locales.contains(locale)) {
      throw ArgumentError.value(
        locale,
        'locale',
        'Add it to NimvelloConfig.locales',
      );
    }
    Get.locale = toLocale(locale);
    _locale.value = Get.locale;
    rebuildApp();
    await storage.set(_localeKey, locale);
  }

  // ---------------------------------------------------------------------------
  // Route guard shorthands — use directly in GetPage.middlewares:
  //
  //   GetPage(name: '/home',  page: () => HomePage(),  middlewares: Nimvello.authOnly)
  //   GetPage(name: '/login', page: () => LoginPage(), middlewares: Nimvello.guestOnly)
  // ---------------------------------------------------------------------------

  /// Requires the user to be authenticated; redirects to login otherwise.
  static List<GetMiddleware> get authOnly => [
    NimvelloMiddleware(guards: const [NimvelloAuthGuard()]),
  ];

  /// Requires the user to be a guest; redirects to [authenticatedRoute] otherwise.
  static List<GetMiddleware> guestOnly({String authenticatedRoute = '/'}) => [
    NimvelloMiddleware(
      guards: [NimvelloGuestGuard(authenticatedRoute: authenticatedRoute)],
    ),
  ];

  /// Wrap arbitrary guards into a middleware list.
  static List<GetMiddleware> guard(List<NimvelloRouteGuard> guards) => [
    NimvelloMiddleware(guards: guards),
  ];

  // ---------------------------------------------------------------------------

  /// Boots isolated services for tests without platform storage channels.
  ///
  /// Pass the app's [locales] to test with its texts instead of their keys.
  /// They are for a boot without a [config], which has its own.
  static Future<void> testBoot({
    NimvelloConfig? config,
    List<String> locales = const [],
    StorageService? storage,
    FeedbackPresenter? feedback,
    List<NimvelloPlugin> plugins = const [],
    BootTimer? timer,
    AuthDriver? authDriver,
  }) async {
    await reset();
    Get.testMode = true;
    await boot(
      config:
          config ??
          NimvelloConfig(
            appName: 'Test',
            apiBaseUrl: 'http://localhost',
            notifications: const NotificationConfig(enabled: false),
            locales: locales,
          ),
      feedback: feedback ?? const NoopFeedbackPresenter(),
      plugins: plugins,
      storage: storage ?? InMemoryStorage(),
      timer: timer,
      authDriver: authDriver,
    );
  }

  /// Signs [user] in without a request, for tests that ran [testBoot] first.
  ///
  /// ```dart
  /// await Nimvello.testBoot();
  /// Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada', roles: ['admin']));
  /// ```
  ///
  /// Stores no token. Without one in the storage of [testBoot], [logout] sends
  /// no request either. Throws a [StateError] outside [testBoot], because it
  /// skips the login endpoint.
  static void actingAs(Authenticatable user) {
    if (!isBooted || !Get.testMode) {
      throw StateError('Call Nimvello.testBoot() before Nimvello.actingAs().');
    }
    auth.currentUser.value = user;
    auth.state.value = SessionState.authenticated;
    feature.syncFromUserFeatures(user.features);
  }

  static Future<void> reset() async {
    Get.reset();
    _plugins.clear();
    _bootReport = null;
    if (locale == null) return;
    _locale.value = null;
    Get.locale = null;
    Get.fallbackLocale = null;
    Get.clearTranslations();
  }

  static Future<void> boot({
    required NimvelloConfig config,
    StorageService? storage,

    FeedbackPresenter? feedback,

    /// HTTP interceptors applied (in order) after the built-in auth injector.
    List<ApiInterceptor> interceptors = const [],

    /// The push adapter, for one that isn't a plugin. Defaults to the first of
    /// [plugins] that is a [PushAdapter], else to [NoopPushAdapter].
    PushAdapter? pushAdapter,

    /// The local-notification adapter, for one that isn't a plugin. Defaults to
    /// the first of [plugins] that is a [LocalNotificationAdapter], else to
    /// [InMemoryLocalNotificationAdapter].
    LocalNotificationAdapter? localAdapter,

    /// Optional handler invoked when a notification is tapped, so the app owns
    /// navigation instead of the notification service. When omitted, the
    /// service falls back to the routes in [NotificationConfig].
    NotificationTapHandler? onNotificationTap,

    /// Official/third-party extensions to self-wire after core services are
    /// registered. Each plugin can add its own services, HTTP interceptors,
    /// and logout lifecycle hooks via the [NimvelloContext] it receives. A
    /// plugin that is a [PushAdapter] or [LocalNotificationAdapter] is used as
    /// such.
    List<NimvelloPlugin> plugins = const [],

    /// Measures startup when given. Read the result from [bootReport], or
    /// receive it live through the timer's [BootObserver].
    BootTimer? timer,

    /// How the app signs in. Defaults to a [TokenApiAuthDriver], configured by
    /// [NimvelloConfig.auth].
    AuthDriver? authDriver,
  }) async {
    _bootReport = null;
    final undo = <void Function()>[];
    try {
      await _bootServices(
        undo: undo,
        config: config,
        storage: storage,
        feedback: feedback,
        interceptors: interceptors,
        pushAdapter: pushAdapter,
        localAdapter: localAdapter,
        onNotificationTap: onNotificationTap,
        plugins: plugins,
        timer: timer,
        authDriver: authDriver,
      );
      _bootReport = timer?.complete();
    } on Object catch (error) {
      _bootReport = timer?.complete(error: error);
      // Take back what was registered, so that a retry starts from nothing.
      for (final step in undo.reversed) {
        try {
          step();
        } catch (_) {
          // The error that failed the boot matters, not this one.
        }
      }
      _plugins.clear();
      rethrow;
    }
  }

  static Future<void> _bootServices({
    required List<void Function()> undo,
    required NimvelloConfig config,
    required StorageService? storage,
    required FeedbackPresenter? feedback,
    required List<ApiInterceptor> interceptors,
    required PushAdapter? pushAdapter,
    required LocalNotificationAdapter? localAdapter,
    required NotificationTapHandler? onNotificationTap,
    required List<NimvelloPlugin> plugins,
    required BootTimer? timer,
    required AuthDriver? authDriver,
  }) async {
    Future<T> measure<T>(
      BootPhase phase,
      String component,
      Future<T> Function() body,
    ) {
      if (timer == null) return body();
      return timer.measure(component, body, phase: phase);
    }

    void put<T>(T dependency) {
      if (!Get.isRegistered<T>()) undo.add(() => Get.delete<T>(force: true));
      Get.put<T>(dependency, permanent: true);
    }

    _plugins.clear();
    Nimvello.config = config;

    if (Get.isRegistered<FeedbackPresenter>()) {
      await Get.delete<FeedbackPresenter>(force: true);
    }
    if (feedback != null) put<FeedbackPresenter>(feedback);

    // Also register NimvelloConfig in GetX so guards can find it.
    put<NimvelloConfig>(config);

    final suppliedStorage = storage;
    storage = await measure<StorageService>(
      BootPhase.storage,
      'storage',
      () async =>
          suppliedStorage ??
          await StorageService(tokenKey: config.auth.tokenStorageKey).init(),
    );
    put<StorageService>(storage);

    if (config.locales.isNotEmpty) {
      await loadTranslations(config.locales);
      Get.fallbackLocale = toLocale(config.locales.first);
      Get.locale = toLocale(
        pickLocale(config.locales, storage.get<String>(_localeKey)),
      );
      _locale.value = Get.locale;
    }

    final api = NimvelloApiService(
      config: config,
      storage: storage,
      interceptors: interceptors,
      // A driver without HTTP keeps its secret away from requests.
      sendToken: authDriver == null || authDriver.http != null,
    );
    put<NimvelloApiService>(api);
    put<ApiHttpClient>(api);

    final lifecycle = LifecycleRegistry();
    put<LifecycleRegistry>(lifecycle);

    final authService = AuthService(
      api: api,
      storage: storage,
      config: config.auth,
      driver: authDriver,
      onUserRefreshed: (user) {
        if (Get.isRegistered<FeatureService>()) {
          Get.find<FeatureService>().syncFromUserFeatures(user.features);
        }
      },
      onLoginSuccess: (user) async {
        // Resolve dependents lazily via Get.find so this hook is unaffected
        // by construction order in boot() (feature/notify are registered
        // after auth below).
        if (Get.isRegistered<FeatureService>()) {
          Get.find<FeatureService>().syncFromUserFeatures(user.features);
        }

        final n = config.notifications;
        if (n.enabled && Get.isRegistered<NotificationService>()) {
          try {
            await Get.find<NotificationService>().initForUser(
              prompt: n.requestPermissionAfterLogin,
            );
          } catch (_) {
            // Notification init failure must not block/fail the primary login flow.
          }
        }
      },
    );
    final auth = await measure(BootPhase.auth, 'auth', authService.init);
    put<AuthService>(auth);
    // A 401 during boot can't end the session yet: the logout hooks below are
    // missing and there is no page to leave. The next request ends it.
    final onUnauthorized = api.onUnauthorized;
    api.onUnauthorized = null;

    final nav = NimvelloNav();
    put<NimvelloNav>(nav);

    final logoutCoordinator = LogoutCoordinator(
      lifecycle: lifecycle,
      auth: auth,
      nav: nav,
      logoutRedirectRoute: config.auth.logoutRedirectRoute,
    );
    put<LogoutCoordinator>(logoutCoordinator);
    auth.attachLogoutCoordinator(logoutCoordinator);

    final permission = PermissionService(
      auth: auth,
      permissionResolver: config.auth.permissionResolver,
    );
    put<PermissionService>(permission);

    final feature = FeatureService(permissionCheck: permission.can);
    put<FeatureService>(feature);
    lifecycle.register(feature);

    final notificationRemote = NotificationRemoteDataSource(
      api: api,
      config: config.notifications,
    );
    put<NotificationRemoteDataSource>(notificationRemote);

    final notificationRepository = NotificationRepositoryImpl(
      notificationRemote,
    );
    put<NotificationRepository>(notificationRepository);

    final resolvedPushAdapter =
        pushAdapter ??
        plugins.whereType<PushAdapter>().firstOrNull ??
        NoopPushAdapter();
    final resolvedLocalAdapter =
        localAdapter ??
        plugins.whereType<LocalNotificationAdapter>().firstOrNull ??
        InMemoryLocalNotificationAdapter();

    final notify = NimvelloNotify(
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
    put<NimvelloNotify>(notify);
    put<NotificationService>(notify);
    if (auth.check && auth.currentUser.value != null) {
      feature.syncFromUserFeatures(auth.currentUser.value!.features);
    }
    if (auth.check && config.notifications.enabled) {
      try {
        await measure(
          BootPhase.notifications,
          'notifications',
          () => notify.initForUser(
            prompt: config.notifications.requestPermissionAfterLogin,
          ),
        );
      } catch (_) {
        // A boot-time notification failure must not leave the locator
        // partially initialized.
      }
    }

    // Two hooks, so that a hanging first one cannot skip the second.
    lifecycle
      ..register(LogoutHook(onBeforeLogout: _disposeNotificationsForLogout))
      ..register(
        LogoutHook(onBeforeLogout: _cancelUserScopedRequestsForLogout),
      );

    put<MediaService>(MediaService());

    for (final p in plugins) {
      if (_plugins.any((existing) => existing.name == p.name)) {
        throw ArgumentError(
          'Plugin with name "${p.name}" is already registered.',
        );
      }
      final context = NimvelloContext(
        config,
        timer: timer,
        component: p.name,
        onRegister: undo.add,
      );
      await measure(BootPhase.plugin, p.name, () => p.register(context));
      _plugins.add(p);
    }
    api.onUnauthorized ??= onUnauthorized;
    // Last, so that a driver that ends the session finds the logout hooks.
    auth.start();
  }
}

Future<void> _disposeNotificationsForLogout() async {
  if (!Get.isRegistered<NotificationService>()) return;

  try {
    await Get.find<NotificationService>().disposeForUser();
  } catch (error) {
    // Notification runtime may be absent or partly initialized.
    debugPrint('Notifications were not fully stopped at logout: $error');
  }
}

Future<void> _cancelUserScopedRequestsForLogout() async {
  if (Get.isRegistered<NimvelloApiService>()) {
    Get.find<NimvelloApiService>().cancelUserScope();
  }
}
