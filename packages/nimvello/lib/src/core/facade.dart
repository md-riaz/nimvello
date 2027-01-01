import 'dart:async';

import 'package:flutter/widgets.dart' show Locale, WidgetsFlutterBinding;
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
// The one testing library that production code imports, for the default storage
// of [Nimvello.testBoot]: a static method can't come from `testing.dart`. See
// the Fake rule in docs/redesign-spec.md.
import 'package:nimvello_storage/testing.dart';

import '../auth/logout_coordinator.dart';
import '../config/config.dart';
import '../features/feature_service.dart';
import '../feedback/feedback_presenter.dart';
import '../localization/localization.dart';
import '../notifications/notification_service.dart';
import '../permissions/permission_service.dart';
import '../routing/nav.dart';
import '../routing/route_guard.dart';
import '../validation/validator.dart';
import 'plugin.dart';
import 'runtime.dart';

class Nimvello {
  static NimvelloRuntime? _runtime;

  /// The registrations of a [boot] that is still running.
  static NimvelloScope? _booting;

  /// The booted app, which every other member reads. Throws a [StateError]
  /// before [boot].
  static NimvelloRuntime get runtime {
    final runtime = _runtime;
    if (runtime == null || runtime.isDisposed) {
      throw StateError(
        'Nimvello is not booted. Await Nimvello.boot() (Nimvello.testBoot() '
        'in a test) first.',
      );
    }
    return runtime;
  }

  /// Whether [boot] (or [testBoot]) has succeeded and not been reset.
  static bool get isBooted => _runtime?.isDisposed == false;

  static NimvelloConfig get config => runtime.config;

  /// Completes when the steps that [boot] runs after the first frame are done,
  /// whether they succeeded or not: notifications (including the answer to a
  /// permission prompt), the plugins' [NimvelloPlugin.afterFirstFrame], the
  /// other translations and the `afterFirstFrame` tasks. Completed when nothing
  /// is booted.
  ///
  /// Don't await it before `runApp`: the steps wait for the first frame.
  static Future<void> get ready =>
      isBooted ? _runtime!.ready : Future<void>.value();

  /// Plugins registered during the last [boot] call, in registration order.
  static List<NimvelloPlugin> get plugins =>
      isBooted ? _runtime!.plugins : const [];

  /// Look up a registered plugin by its concrete type, e.g.
  /// `Nimvello.plugin<OfflinePlugin>()`. Returns null if not registered.
  static T? plugin<T extends NimvelloPlugin>() {
    for (final p in plugins) {
      if (p is T) return p;
    }
    return null;
  }

  /// Startup timings of the last [boot], or null when it ran without a
  /// [BootTimer]. Also set when that boot failed.
  static BootReport? get bootReport => _bootReport;
  static BootReport? _bootReport;

  /// The HTTP API. [boot] creates a [NimvelloApiService] unless it is given
  /// another [ApiClient].
  static ApiClient get api => runtime.api;
  static AuthService get auth => runtime.auth;
  static LogoutCoordinator get logoutCoordinator => runtime.logoutCoordinator;
  static NotificationService get notify => runtime.notify;
  static NimvelloStorage get storage => runtime.storage;
  static NimvelloNav get nav => runtime.nav;
  static FeedbackPresenter get feedback => runtime.feedback;
  static PermissionService get permission => runtime.permission;
  static FeatureService get feature => runtime.feature;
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

  /// The current locale, or null when [NimvelloConfig.locales] is empty.
  /// Reactive, so an `Obx` may read it.
  static Locale? get locale => activeLocale.value;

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
    activeLocale.value = Get.locale;
    rebuildApp();
    await storage.set(localeStorageKey, locale);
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

  /// Takes the app down: [NimvelloRuntime.dispose], also for a [boot] that is
  /// still running, which then fails. Then clears GetX, with what the app
  /// registered there. Stored data stays.
  static Future<void> reset() async {
    final booting = _booting;
    final runtime = _runtime;
    _booting = null;
    _bootReport = null;
    if (booting != null) await booting.dispose();
    if (runtime != null) {
      await runtime.dispose();
      if (identical(_runtime, runtime)) _runtime = null;
    }
    Get.reset();
  }

  /// Wires the app up. It returns as soon as the first page can be chosen and
  /// painted: storage, the current and the fallback locale, the stored session
  /// and [NimvelloPlugin.register]. Call `runApp` right after it. Everything
  /// else runs after the first frame; see [ready].
  ///
  /// Nothing is in GetX before every plugin has registered. A boot that fails
  /// disposes what it created and can be tried again. Throws a [StateError]
  /// when the app is booted or booting; [reset] it first.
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

    /// Replaces what [Nimvello.permission] answers.
    /// Defaults to an [AuthPermissionService], which reads the signed-in user.
    PermissionService? permission,

    /// Replaces what [Nimvello.notify] returns.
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
    if (_booting != null || isBooted) {
      throw StateError(
        'Nimvello is already booted. Call Nimvello.reset() before booting '
        'again.',
      );
    }
    final scope = _booting = NimvelloScope();
    _bootReport = null;
    final BuiltRuntime built;
    try {
      // A runtime that was disposed may still be closing.
      final previous = _runtime;
      if (previous != null) await previous.dispose();
      built = await buildRuntime(
        scope: scope,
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
        afterFirstFrame: afterFirstFrame,
      );
      scope.publish();
      _runtime = built.runtime;
      _bootReport = timer?.complete();
    } on Object catch (error) {
      _bootReport = timer?.complete(error: error);
      await scope.dispose();
      rethrow;
    } finally {
      if (identical(_booting, scope)) _booting = null;
    }
    await built.start(defer: deferStartup);
  }
}
