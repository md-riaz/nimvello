import 'dart:async';

import 'package:flutter/widgets.dart' show WidgetsBinding, debugPrint;
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import '../auth/logout_coordinator.dart';
import '../config/config.dart';
import '../features/feature_service.dart';
import '../feedback/feedback_presenter.dart';
import '../http/api_service.dart';
import '../localization/localization.dart';
import '../permissions/permission_service.dart';
import '../theme/theme.dart';
import 'plugin.dart';

/// `nimvello.locale` in storage holds the locale the user chose.
const localeStorageKey = 'nimvello.locale';

/// One booted app: its services, its plugins and how to take them down.
/// `Nimvello.boot()` creates it, and `Nimvello.x` reads it.
final class NimvelloRuntime {
  NimvelloRuntime._({
    required NimvelloScope scope,
    required this.config,
    required this.storage,
    required this.api,
    required this.auth,
    required this.nav,
    required this.feedback,
    required this.permission,
    required this.feature,
    required this.theme,
    required this.logoutCoordinator,
    required List<NimvelloPlugin> plugins,
  }) : _scope = scope, // ignore: prefer_initializing_formals
       plugins = List.unmodifiable(plugins);

  final NimvelloConfig config;
  final NimvelloStorage storage;
  final ApiClient api;
  final AuthService auth;
  final NimvelloNav nav;
  final FeedbackPresenter feedback;
  final PermissionService permission;
  final FeatureService feature;
  final NimvelloTheme theme;
  final LogoutCoordinator logoutCoordinator;

  /// In registration order.
  final List<NimvelloPlugin> plugins;

  final NimvelloScope _scope;
  final _ready = Completer<void>();

  /// Completes when the steps that run after the first frame are done, see
  /// `Nimvello.ready`.
  Future<void> get ready => _ready.future;

  bool get isDisposed => _scope.isDisposed;

  /// Takes the app down: removes what boot put in GetX and closes what it
  /// opened, in the reverse order of creation. Stored data stays. Calling it
  /// again returns the same future.
  Future<void> dispose() {
    if (!_ready.isCompleted) _ready.complete();
    return _scope.dispose();
  }
}

/// A runtime that is built and not yet started. [start] runs the steps that the
/// first frame doesn't need, after it when [defer] is `true`, else before the
/// future completes.
typedef BuiltRuntime = ({
  NimvelloRuntime runtime,
  Future<void> Function({required bool defer}) start,
});

/// Builds the services and registers the plugins in [scope]. Nothing is in GetX
/// before the caller publishes the scope, and disposing it undoes a failure.
Future<BuiltRuntime> buildRuntime({
  required NimvelloScope scope,
  required NimvelloConfig config,
  required NimvelloStorage? storage,
  required FeedbackPresenter? feedback,
  required NimvelloNav? nav,
  required PermissionService? permission,
  required NimvelloTheme? theme,
  required List<ApiInterceptor> interceptors,
  required List<NimvelloPlugin> plugins,
  required BootTimer? timer,
  required AuthDriver? authDriver,
  required ApiClient? api,
  required List<Future<void> Function()> afterFirstFrame,
}) async {
  Future<T> measure<T>(
    BootPhase phase,
    String component,
    Future<T> Function() body,
  ) {
    if (timer == null) return body();
    return timer.measure(component, body, phase: phase);
  }

  if (feedback != null) scope.put<FeedbackPresenter>(feedback);
  // Also in GetX, so that the route guards find it.
  scope.put<NimvelloConfig>(config);

  final suppliedStorage = storage;
  final store = await measure<NimvelloStorage>(
    BootPhase.storage,
    'storage',
    () async =>
        suppliedStorage ??
        await StorageService(tokenKey: config.auth.tokenStorageKey).init(),
  );
  scope.put<NimvelloStorage>(store);
  final themeMode = theme ?? NimvelloTheme(store);
  scope.put<NimvelloTheme>(themeMode);

  // Read while the session is restored below; neither needs the other.
  var locales = Future<void>.value();
  if (config.locales.isNotEmpty) {
    scope.onDispose(forgetLocale);
    locales = startLocale(
      config.locales,
      store.get<String>(localeStorageKey),
      isStale: () => scope.isDisposed,
    );
  }

  late final AuthService auth;
  if (api != null) interceptors.forEach(api.addInterceptor);
  final client =
      api ??
      NimvelloApiService(
        config: config,
        session: () => auth.requestSession(),
        interceptors: interceptors,
      );
  // A supplied client is found by the same types as the built-in one.
  if (client is NimvelloApiService) scope.put<NimvelloApiService>(client);
  if (client is ApiHttpClient) scope.put<ApiHttpClient>(client);
  scope.put<ApiClient>(client);

  final lifecycle = LifecycleRegistry();
  scope.put<LifecycleRegistry>(lifecycle);

  // Created after auth, whose callbacks use it.
  FeatureService? features;

  // A 401 during boot can't end the session: the logout hooks below are
  // missing and there is no page to leave. The next request ends it.
  var hooksInPlace = false;

  auth = AuthService(
    api: client,
    storage: store,
    config: config.auth,
    driver: authDriver,
    canEndSession: () => hooksInPlace,
    onUserRefreshed: (user) => features?.syncFromUserFeatures(user.features),
    onLoginSuccess: (user) async {
      features?.syncFromUserFeatures(user.features);
      await lifecycle.signedIn();
    },
  );
  scope.onStop(auth.abandon);
  final restore = measure(BootPhase.auth, 'auth', auth.init);
  await Future.wait<void>([locales, restore]);
  scope.put<AuthService>(auth);

  final navigation = nav ?? NimvelloNav();
  scope.put<NimvelloNav>(navigation);

  Future<void> cancelUserRequests() async => client.cancelUserScope();

  final logoutCoordinator = LogoutCoordinator(
    lifecycle: lifecycle,
    auth: auth,
    nav: navigation,
    logoutRedirectRoute: config.auth.logoutRedirectRoute,
    cancelUserRequests: cancelUserRequests,
    forgetUser: () {
      features?.forgetUser();
      lifecycle.forgetUser();
    },
  );
  scope.put<LogoutCoordinator>(logoutCoordinator);
  auth.attachLogoutCoordinator(logoutCoordinator);

  final permissions =
      permission ??
      AuthPermissionService(
        auth: auth,
        permissionResolver: config.auth.permissionResolver,
      );
  scope.put<PermissionService>(permissions);

  final feature = features = FeatureService(permissionCheck: permissions.can);
  scope.put<FeatureService>(feature);
  scope.put<FeatureCheck>(feature);
  lifecycle.register(feature);

  if (auth.check && auth.currentUser.value != null) {
    feature.syncFromUserFeatures(auth.currentUser.value!.features);
  }
  lifecycle.register(
    LogoutHook(id: 'nimvello.requests', onBeforeLogout: cancelUserRequests),
  );

  final all = List<NimvelloPlugin>.unmodifiable(plugins);
  final registered = <NimvelloPlugin>[];
  for (final p in plugins) {
    if (registered.any((existing) => existing.name == p.name)) {
      throw ArgumentError(
        'Plugin with name "${p.name}" is already registered.',
      );
    }
    final context = NimvelloContext(
      config,
      timer: timer,
      component: p.name,
      scope: scope,
      plugins: all,
    );
    await measure(BootPhase.plugin, p.name, () => p.register(context));
    registered.add(p);
  }
  hooksInPlace = true;

  final runtime = NimvelloRuntime._(
    scope: scope,
    config: config,
    storage: store,
    api: client,
    auth: auth,
    nav: navigation,
    feedback: feedback ?? const NoopFeedbackPresenter(),
    permission: permissions,
    feature: feature,
    theme: themeMode,
    logoutCoordinator: logoutCoordinator,
    plugins: registered,
  );
  final tasks = List.of(afterFirstFrame);

  Future<void> start({required bool defer}) async {
    Future<void> run() => _start(runtime, tasks: tasks, timer: timer);
    if (defer) {
      _onFirstFrame(runtime, run);
    } else {
      await run();
    }
  }

  return (runtime: runtime, start: start);
}

void _onFirstFrame(NimvelloRuntime runtime, Future<void> Function() run) {
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) {
    if (runtime.isDisposed) return;
    // A frame before runApp painted nothing.
    if (binding.rootElement == null) return _onFirstFrame(runtime, run);
    unawaited(run());
  });
  // Booting behind a splash page that is already up.
  if (binding.rootElement != null) binding.ensureVisualUpdate();
}

/// The part of startup that the first frame doesn't need.
Future<void> _start(
  NimvelloRuntime runtime, {
  required List<Future<void> Function()> tasks,
  required BootTimer? timer,
}) async {
  final config = runtime.config;

  Future<void> step(
    BootPhase phase,
    String component,
    Future<void> Function() body, {
    String? parent,
  }) async {
    if (runtime.isDisposed) return;
    try {
      if (timer == null) {
        await body();
      } else {
        await timer.measure(component, body, phase: phase, parent: parent);
      }
    } catch (error, stackTrace) {
      if (runtime.isDisposed) return;
      debugPrint(
        'Startup step ${parent ?? component} failed: $error\n$stackTrace',
      );
    }
  }

  // Returns at once; the driver reconnects on its own.
  await step(BootPhase.auth, 'resume', () async => runtime.auth.start());
  await Future.wait([
    for (final p in runtime.plugins)
      step(
        BootPhase.plugin,
        'after_first_frame',
        () => p.afterFirstFrame(
          NimvelloContext(
            config,
            timer: timer,
            component: p.name,
            scope: runtime._scope,
            plugins: runtime.plugins,
          ),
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
  if (!runtime._ready.isCompleted) runtime._ready.complete();
}
