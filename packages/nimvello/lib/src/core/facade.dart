import 'dart:async';

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails;
import 'package:flutter/widgets.dart'
    show Locale, WidgetsBinding, WidgetsFlutterBinding, debugPrint;
import 'package:get/get.dart';
import 'package:nimvello_http/nimvello_http.dart';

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
// The one testing library that production code imports, for the default storage
// of [Nimvello.testBoot]: a static method can't come from `testing.dart`. See
// the Fake rule in docs/redesign-spec.md.
import 'package:nimvello_storage/testing.dart';

import '../validation/validator.dart';
import 'plugin.dart';

class Nimvello {
  static late NimvelloConfig config;

  /// Whether [boot] (or [testBoot]) has been called and not subsequently reset.
  static bool get isBooted => Get.isRegistered<NimvelloConfig>();

  static final List<NimvelloPlugin> _plugins = [];

  /// Goes up with every boot and reset, so that the deferred steps of an
  /// earlier boot stop.
  static int _generation = 0;
  static Completer<void>? _ready;

  /// Completes when the steps that [boot] runs after the first frame are done,
  /// whether they succeeded or not: notifications (including the answer to a
  /// permission prompt), the plugins' [NimvelloPlugin.afterFirstFrame], the
  /// other translations and the `afterFirstFrame` tasks. Completed when nothing
  /// is booted.
  ///
  /// Don't await it before `runApp`: the steps wait for the first frame.
  static Future<void> get ready => _ready?.future ?? Future<void>.value();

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

  /// The HTTP API. [boot] registers a [NimvelloApiService] unless it is given
  /// another [ApiClient].
  static ApiClient get api => Get.find<ApiClient>();
  static AuthService get auth => Get.find<AuthService>();
  static LogoutCoordinator get logoutCoordinator =>
      Get.find<LogoutCoordinator>();
  static NotificationService get notify => Get.find<NotificationService>();
  static NimvelloStorage get storage => Get.find<NimvelloStorage>();
  static NimvelloNav get nav => Get.find<NimvelloNav>();
  static FeedbackPresenter get feedback => Get.isRegistered<FeedbackPresenter>()
      ? Get.find<FeedbackPresenter>()
      : const NoopFeedbackPresenter();
  static PermissionService get permission => Get.find<PermissionService>();
  static FeatureService get feature => Get.find<FeatureService>();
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

  /// Ends the session, see [AuthService.logout].
  static Future<CleanupResult> logout() => auth.logout();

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
    // Only the start and fallback locale are read before the first frame.
    if (!Get.translations.containsKey(locale)) await loadTranslations([locale]);
    Get.locale = toLocale(locale);
    _locale.value = Get.locale;
    rebuildApp();
    await storage.set(_localeKey, locale);
  }

  // ---------------------------------------------------------------------------
  // Route guard shorthands — use directly in GetPage.middlewares:
  //
  //   GetPage(name: '/home',  page: () => HomePage(),  middlewares: Nimvello.authOnly)
  //   GetPage(name: '/login', page: () => LoginPage(), middlewares: Nimvello.guestOnly())
  //
  // Only GetMaterialApp runs them. An app with a MaterialApp checks
  // Nimvello.auth.check where its router builds the page.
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
    NimvelloStorage? storage,
    FeedbackPresenter? feedback,
    NimvelloNav? nav,
    PermissionService? permission,
    NotificationService? notify,
    List<NimvelloPlugin> plugins = const [],
    BootTimer? timer,
    AuthDriver? authDriver,
    ApiClient? api,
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
      nav: nav,
      permission: permission,
      notify: notify,
      plugins: plugins,
      storage: storage ?? FakeStorage(),
      timer: timer,
      authDriver: authDriver,
      api: api,
      deferStartup: false,
    );
  }

  /// Signs [user] in without a request, for tests that ran [testBoot] first.
  ///
  /// ```dart
  /// await Nimvello.testBoot();
  /// Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada', roles: ['admin']));
  /// ```
  ///
  /// Stores nothing. Requests carry [token]; without one they carry none and
  /// [logout] sends no request. Throws a [StateError] outside [testBoot],
  /// because it skips the login endpoint.
  static void actingAs(Authenticatable user, {String? token}) {
    if (!isBooted || !Get.testMode) {
      throw StateError('Call Nimvello.testBoot() before Nimvello.actingAs().');
    }
    auth.actAs(user, token: token);
    feature.syncFromUserFeatures(user.features);
  }

  static Future<void> reset() async {
    _endStartup();
    if (Get.isRegistered<NotificationService>()) {
      Get.find<NotificationService>().abandon();
    }
    if (Get.isRegistered<AuthService>()) Get.find<AuthService>().abandon();
    Get.reset();
    _plugins.clear();
    _bootReport = null;
    if (locale == null) return;
    _locale.value = null;
    Get.locale = null;
    Get.fallbackLocale = null;
    Get.clearTranslations();
  }

  /// Wires the app up. It returns as soon as the first page can be chosen and
  /// painted: storage, the current and the fallback locale, the stored session
  /// and [NimvelloPlugin.register]. Call `runApp` right after it. Everything
  /// else runs after the first frame; see [ready].
  static Future<void> boot({
    required NimvelloConfig config,

    /// Defaults to a [StorageService] with the token key of [config].
    NimvelloStorage? storage,

    FeedbackPresenter? feedback,

    /// What [Nimvello.nav] returns. Defaults to [NimvelloNav.new], on the
    /// navigator of `Get.key`.
    NimvelloNav? nav,

    /// Replaces the HTTP client, which tests do with a `FakeApiClient`. It
    /// brings its own base URL, token, timeouts and response shape: those in
    /// [config] are for the built-in client. A plugin that needs an
    /// [ApiHttpClient], such as offline sync, doesn't boot with one that isn't.
    ApiClient? api,

    /// Replaces what [Nimvello.permission] answers, also after an earlier boot.
    /// Defaults to an [AuthPermissionService], which reads the signed-in user.
    PermissionService? permission,

    /// Replaces what [Nimvello.notify] returns, also after an earlier boot.
    /// Defaults to a [NimvelloNotify]. A replacement brings its own adapters,
    /// server calls and tap routing: [pushAdapter], [localAdapter],
    /// [onNotificationTap] and adapter plugins are for the built-in one.
    NotificationService? notify,

    /// HTTP interceptors applied (in order) after the built-in auth injector.
    List<ApiInterceptor> interceptors = const [],

    /// The push adapter, for one that isn't a plugin. Defaults to the first of
    /// [plugins] that is a [PushAdapter], else to [NoopPushAdapter].
    PushAdapter? pushAdapter,

    /// The local-notification adapter, for one that isn't a plugin. Defaults to
    /// the first of [plugins] that is a [LocalNotificationAdapter], else to
    /// [NoopLocalNotificationAdapter].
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

    /// The app's own startup work that the first frame doesn't need, run after
    /// it, all at the same time. An error is reported like a plugin's, see
    /// [NimvelloPlugin.afterFirstFrame].
    List<Future<void> Function()> afterFirstFrame = const [],

    /// Pass `false` where no widget will ever be shown, such as a background
    /// isolate: then boot runs the deferred steps itself before it returns.
    bool deferStartup = true,
  }) async {
    // The device's languages and the storage plugins need it, in a background
    // isolate too.
    WidgetsFlutterBinding.ensureInitialized();
    _endStartup();
    final generation = _generation;
    _bootReport = null;
    final undo = <void Function()>[];
    try {
      await _bootServices(
        undo: undo,
        config: config,
        storage: storage,
        feedback: feedback,
        nav: nav,
        permission: permission,
        notify: notify,
        interceptors: interceptors,
        pushAdapter: pushAdapter,
        localAdapter: localAdapter,
        onNotificationTap: onNotificationTap,
        plugins: plugins,
        timer: timer,
        authDriver: authDriver,
        api: api,
      );
      _bootReport = timer?.complete();
      final ready = _ready = Completer<void>();
      Future<void> start() => _start(
        generation: generation,
        ready: ready,
        config: config,
        plugins: List.of(_plugins),
        tasks: List.of(afterFirstFrame),
        timer: timer,
      );
      if (deferStartup) {
        _onFirstFrame(generation, start);
      } else {
        await start();
      }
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

  static void _endStartup() {
    _generation++;
    if (_ready case final ready? when !ready.isCompleted) ready.complete();
    _ready = null;
  }

  static void _onFirstFrame(int generation, Future<void> Function() start) {
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (generation != _generation) return;
      // A frame before runApp painted nothing.
      if (binding.rootElement == null) {
        return _onFirstFrame(generation, start);
      }
      unawaited(start());
    });
    // Booting behind a splash page that is already up.
    if (binding.rootElement != null) binding.ensureVisualUpdate();
  }

  /// The part of startup that the first frame doesn't need.
  static Future<void> _start({
    required int generation,
    required Completer<void> ready,
    required NimvelloConfig config,
    required List<NimvelloPlugin> plugins,
    required List<Future<void> Function()> tasks,
    required BootTimer? timer,
  }) async {
    Future<void> step(
      BootPhase phase,
      String component,
      Future<void> Function() body, {
      String? parent,
    }) async {
      if (generation != _generation) return;
      try {
        if (timer == null) {
          await body();
        } else {
          await timer.measure(component, body, phase: phase, parent: parent);
        }
      } catch (error, stackTrace) {
        if (generation != _generation) return;
        debugPrint(
          'Startup step ${parent ?? component} failed: $error\n$stackTrace',
        );
      }
    }

    // Returns at once; the driver reconnects on its own.
    await step(BootPhase.auth, 'resume', () async => auth.start());
    await Future.wait([
      if (config.notifications.enabled)
        step(BootPhase.notifications, 'notifications', () async {
          // Also false while a logout runs. A guest's taps and presses, and
          // the one that launched the app, need no user.
          if (!auth.check) return notify.initLocal();
          await notify.initForUser(
            prompt: config.notifications.requestPermissionAfterLogin,
          );
        }),
      for (final p in plugins)
        step(
          BootPhase.plugin,
          'after_first_frame',
          () => p.afterFirstFrame(
            NimvelloContext(config, timer: timer, component: p.name),
          ),
          parent: p.name,
        ),
      if (config.locales.any((l) => !Get.translations.containsKey(l)))
        step(
          BootPhase.app,
          'translations',
          () => loadTranslations([
            for (final l in config.locales)
              if (!Get.translations.containsKey(l)) l,
          ]),
        ),
      for (final task in tasks) step(BootPhase.app, 'app_task', task),
    ]);
    if (!ready.isCompleted) ready.complete();
  }

  static Future<void> _bootServices({
    required List<void Function()> undo,
    required NimvelloConfig config,
    required NimvelloStorage? storage,
    required FeedbackPresenter? feedback,
    required NimvelloNav? nav,
    required PermissionService? permission,
    required NotificationService? notify,
    required List<ApiInterceptor> interceptors,
    required PushAdapter? pushAdapter,
    required LocalNotificationAdapter? localAdapter,
    required NotificationTapHandler? onNotificationTap,
    required List<NimvelloPlugin> plugins,
    required BootTimer? timer,
    required AuthDriver? authDriver,
    required ApiClient? api,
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

    // put() keeps the instance of an earlier boot, so a replacement needs the
    // place to be free. Returns what it took out.
    Future<T?> makeRoom<T>(T? replacement) async {
      if (replacement == null || !Get.isRegistered<T>()) return null;
      final previous = Get.find<T>();
      if (identical(previous, replacement)) return null;
      await Get.delete<T>(force: true);
      undo.add(() => Get.put<T>(previous, permanent: true));
      return previous;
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
    storage = await measure<NimvelloStorage>(
      BootPhase.storage,
      'storage',
      () async =>
          suppliedStorage ??
          await StorageService(tokenKey: config.auth.tokenStorageKey).init(),
    );
    put<NimvelloStorage>(storage);

    // Read while the session is restored below; neither needs the other.
    final locales = config.locales.isEmpty
        ? Future<void>.value()
        : _loadLocale(config.locales, storage.get<String>(_localeKey));

    late final AuthService authService;
    if (api != null) interceptors.forEach(api.addInterceptor);
    final client =
        api ??
        NimvelloApiService(
          config: config,
          session: () => authService.requestSession(),
          interceptors: interceptors,
        );
    // A supplied client is found by the same types as the built-in one.
    if (client is NimvelloApiService) put<NimvelloApiService>(client);
    if (client is ApiHttpClient) put<ApiHttpClient>(client);
    put<ApiClient>(client);

    final lifecycle = LifecycleRegistry();
    put<LifecycleRegistry>(lifecycle);

    // A 401 during boot can't end the session: the logout hooks below are
    // missing and there is no page to leave. The next request ends it.
    var hooksInPlace = false;

    authService = AuthService(
      api: client,
      storage: storage,
      config: config.auth,
      driver: authDriver,
      canEndSession: () => hooksInPlace,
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
          } catch (error, stackTrace) {
            // Only a replacement throws here; it must not fail the login.
            _reportNotificationError(error, stackTrace, 'while starting');
          }
        }
      },
    );
    final restore = measure(BootPhase.auth, 'auth', authService.init);
    await Future.wait<void>([locales, restore]);
    final auth = await restore;
    put<AuthService>(auth);
    final navigation = nav ?? NimvelloNav();
    put<NimvelloNav>(navigation);

    final logoutCoordinator = LogoutCoordinator(
      lifecycle: lifecycle,
      auth: auth,
      nav: navigation,
      logoutRedirectRoute: config.auth.logoutRedirectRoute,
      cancelUserRequests: _cancelUserScopedRequestsForLogout,
      forgetUser: _forgetUser,
    );
    put<LogoutCoordinator>(logoutCoordinator);
    auth.attachLogoutCoordinator(logoutCoordinator);

    final permissions =
        permission ??
        AuthPermissionService(
          auth: auth,
          permissionResolver: config.auth.permissionResolver,
        );
    await makeRoom<PermissionService>(permission);
    put<PermissionService>(permissions);

    // Feature and notification services outlive a boot, so they ask whatever
    // is registered when they check.
    const registered = _RegisteredPermissionService();
    final feature = FeatureService(permissionCheck: registered.can);
    put<FeatureService>(feature);
    lifecycle.register(feature);

    final notificationRemote = NotificationRemoteDataSource(
      api: client,
      config: config.notifications,
    );
    put<NotificationRemoteDataSource>(notificationRemote);

    final notificationRepository = NotificationRepositoryImpl(
      notificationRemote,
    );
    put<NotificationRepository>(notificationRepository);

    final replacedNotify = await makeRoom<NotificationService>(notify);
    put<NotificationService>(
      notify ??
          NimvelloNotify(
            repository: notificationRepository,
            pushAdapter:
                pushAdapter ??
                plugins.whereType<PushAdapter>().firstOrNull ??
                NoopPushAdapter(),
            localAdapter:
                localAdapter ??
                plugins.whereType<LocalNotificationAdapter>().firstOrNull ??
                const NoopLocalNotificationAdapter(),
            onNotificationTap: onNotificationTap,
            auth: auth,
            feature: feature,
            permission: registered,
            nav: navigation,
            config: config.notifications,
          ),
    );
    if (auth.check && auth.currentUser.value != null) {
      feature.syncFromUserFeatures(auth.currentUser.value!.features);
    }
    // Two hooks, so that a hanging first one cannot skip the second.
    lifecycle
      ..register(
        const LogoutHook(
          id: 'nimvello.notifications',
          onBeforeLogout: _disposeNotificationsForLogout,
        ),
      )
      ..register(
        const LogoutHook(
          id: 'nimvello.requests',
          onBeforeLogout: _cancelUserScopedRequestsForLogout,
        ),
      );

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
    hooksInPlace = true;
    // Only now: a boot that fails puts the earlier service back.
    replacedNotify?.abandon();
  }

  static Future<void> _loadLocale(List<String> locales, String? saved) async {
    final current = pickLocale(locales, saved);
    await loadTranslations({locales.first, current}.toList());
    Get.fallbackLocale = toLocale(locales.first);
    Get.locale = toLocale(current);
    _locale.value = Get.locale;
  }
}

/// Forwards every check to the registered [PermissionService].
class _RegisteredPermissionService implements PermissionService {
  const _RegisteredPermissionService();

  PermissionService get _current => Get.find<PermissionService>();

  @override
  bool can(String permission) => _current.can(permission);

  @override
  bool cannot(String permission) => _current.cannot(permission);

  @override
  bool hasRole(String role) => _current.hasRole(role);

  @override
  bool hasAnyRole(Iterable<String> roles) => _current.hasAnyRole(roles);

  @override
  bool hasAllPermissions(Iterable<String> permissions) =>
      _current.hasAllPermissions(permissions);
}

Future<void> _disposeNotificationsForLogout() async {
  if (!Get.isRegistered<NotificationService>()) return;

  try {
    await Get.find<NotificationService>().disposeForUser();
  } catch (error, stackTrace) {
    // Only a replacement throws here; it must not stop the logout.
    _reportNotificationError(error, stackTrace, 'while stopping at logout');
  }
}

/// Hands an error of a notification service that nobody waits for to
/// `FlutterError.onError`, where an app collects its errors.
void _reportNotificationError(Object error, StackTrace stack, String context) {
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: 'nimvello notifications',
      context: ErrorDescription(context),
    ),
  );
}

/// What the framework holds of the user in memory. Nothing stored is touched.
void _forgetUser() {
  if (Get.isRegistered<FeatureService>()) {
    Get.find<FeatureService>().forgetUser();
  }
  if (Get.isRegistered<NotificationService>()) {
    Get.find<NotificationService>().forgetUser();
  }
}

Future<void> _cancelUserScopedRequestsForLogout() async {
  if (Get.isRegistered<ApiClient>()) {
    Get.find<ApiClient>().cancelUserScope();
  }
}
