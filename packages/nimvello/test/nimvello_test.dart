import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello/nimvello.dart'
    hide
        AppNotification,
        InMemoryLocalNotificationAdapter,
        NoopPushAdapter,
        NotificationConfig,
        NotificationPayload,
        PushProvider;
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_media/nimvello_media.dart' as media;
import 'package:nimvello/testing.dart';

void main() {
  setUp(() {
    Get.testMode = true;
    // Back the secure enclave with an in-memory mock so token round-trips work
    // under flutter_test without the (opt-in, off-by-default) plaintext fallback.
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    Get.reset();
  });

  test('validator handles required and email rules', () {
    expect(Nimvello.validator.required(''), isNotNull);
    expect(Nimvello.validator.required('ok'), isNull);
    expect(Nimvello.validator.email('bad'), isNotNull);
    expect(Nimvello.validator.email('admin@example.com'), isNull);
  });

  test('umbrella and standalone media share the same upload contract', () {
    final media.UploadAdapter adapter = LaravelMediaAdapter();
    expect(adapter, isA<UploadAdapter>());
    expect(MediaService, media.MediaService);
    expect(MediaAttachment, media.MediaAttachment);
  });

  test('api response maps Laravel validation errors', () {
    final response = ApiResponse<Object?>.fromJson({
      'success': false,
      'message': 'The email field is required.',
      'errors': {
        'email': ['The email field is required.'],
      },
    });

    expect(response.success, isFalse);
    expect(response.errors['email'], ['The email field is required.']);
  });

  test(
    'api service normalizes Laravel validation errors without network',
    () async {
      final api = await _apiService((options) {
        expect(options.path, '/users');
        expect(options.headers['Authorization'], 'Bearer test-token');
        return _jsonResponse(422, {
          'message': 'The given data was invalid.',
          'errors': {
            'email': ['The email field is required.'],
            'password': 'Password is too short.',
          },
        });
      }, token: 'test-token');

      expect(
        api.post<Object?>('/users', data: {'email': ''}),
        throwsA(
          isA<ApiException>()
              .having(
                (error) => error.message,
                'message',
                'The given data was invalid.',
              )
              .having((error) => error.statusCode, 'statusCode', 422)
              .having((error) => error.errors['email'], 'email errors', [
                'The email field is required.',
              ])
              .having((error) => error.errors['password'], 'password errors', [
                'Password is too short.',
              ]),
        ),
      );
    },
  );

  test('api service preserves status on non-json error responses', () async {
    final api = await _apiService(
      (_) => ResponseBody.fromString('Server exploded', 500),
    );

    expect(
      api.get<Object?>('/boom'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.statusCode, 'statusCode', 500)
            .having((error) => error.errors, 'errors', isEmpty)
            .having((error) => error.message, 'message', isNotEmpty),
      ),
    );
  });

  test('api service normalizes a connection-level DioException into an '
      'ApiException with isConnectionError set, so callers never see the raw '
      'DioException', () async {
    final api = await _apiService((options) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'Connection failed',
      );
    });

    await expectLater(
      api.get<Object?>('/todos'),
      throwsA(
        isA<ApiException>()
            .having(
              (error) => error.isConnectionError,
              'isConnectionError',
              isTrue,
            )
            .having((error) => error.statusCode, 'statusCode', isNull),
      ),
    );
  });

  test('api service does not flag a well-formed error response as a '
      'connection error', () async {
    final api = await _apiService(
      (_) => ResponseBody.fromString('Server exploded', 500),
    );

    await expectLater(
      api.get<Object?>('/boom'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.isConnectionError,
          'isConnectionError',
          isFalse,
        ),
      ),
    );
  });

  test('auth user parses roles permissions features and defaults safely', () {
    final user = AuthUser.fromJson({
      'id': 1.5,
      'name': 42,
      'email': 'admin@example.com',
      'roles': ['admin', 7],
      'permissions': ['users.view'],
      'features': ['users'],
    });

    expect(user.id, 1);
    expect(user.name, '42');
    expect(user.email, 'admin@example.com');
    expect(user.roles, ['admin', '7']);
    expect(user.permissions, ['users.view']);
    expect(user.features, ['users']);

    final fallback = AuthUser.fromJson({'roles': 'admin'});
    expect(fallback.id, 0);
    expect(fallback.name, isEmpty);
    expect(fallback.email, isNull);
    expect(fallback.roles, isEmpty);
  });

  test(
    'permission service reflects current auth user roles and permissions',
    () async {
      final auth = await _authService();
      final service = AuthPermissionService(auth: auth);

      expect(service.can('users.view'), isFalse);
      expect(service.cannot('users.view'), isTrue);
      expect(service.hasRole('admin'), isFalse);

      auth.currentUser.value = const AuthUser(
        id: 1,
        name: 'Admin',
        email: 'admin@example.com',
        roles: ['admin', 'editor'],
        permissions: ['users.view', 'users.create'],
      );

      expect(service.can('users.view'), isTrue);
      expect(service.cannot('users.delete'), isTrue);
      expect(service.hasRole('admin'), isTrue);
      expect(service.hasAnyRole(['viewer', 'editor']), isTrue);
      expect(service.hasAnyRole(['viewer', 'guest']), isFalse);
      expect(service.hasAllPermissions(['users.view', 'users.create']), isTrue);
      expect(
        service.hasAllPermissions(['users.view', 'users.delete']),
        isFalse,
      );
    },
  );

  test('feature service registers, toggles, syncs, filters permissions, and flushes scope', () async {
    final auth = await _authService();
    auth.currentUser.value = const AuthUser(
      id: 1,
      name: 'Admin',
      email: 'admin@example.com',
      permissions: ['reports.view'],
    );
    Get.put<PermissionService>(AuthPermissionService(auth: auth));

    final service = FeatureService(
      permissionCheck: Get.find<PermissionService>().can,
    );
    service.registerAll([
      const NimvelloFeature(
        id: 'reports',
        name: 'Reports',
        permission: 'reports.view',
        menuItems: [
          NimvelloMenuItem(label: 'Reports', route: '/reports'),
          NimvelloMenuItem(
            label: 'Reports Admin',
            route: '/reports/admin',
            permission: 'reports.admin',
          ),
        ],
      ),
      const NimvelloFeature(
        id: 'billing',
        name: 'Billing',
        permission: 'billing.view',
        menuItems: [NimvelloMenuItem(label: 'Billing', route: '/billing')],
      ),
    ]);

    expect(service.canAccess('reports'), isFalse);

    service.enable('reports');
    service.enable('billing');

    expect(service.enabled('reports'), isTrue);
    expect(service.canAccess('reports'), isTrue);
    expect(service.canAccess('billing'), isFalse);
    expect(service.menuItems.map((item) => item.label), ['Reports']);

    service.disable('reports');
    expect(service.enabled('reports'), isFalse);
    expect(service.canAccess('reports'), isFalse);

    service.syncFromUserFeatures(['reports']);
    expect(service.enabled('reports'), isTrue);
    // Enabled by the app, so a sync of the user's features keeps it.
    expect(service.enabled('billing'), isTrue);

    await service.flushUserScope();
    expect(service.enabled('billing'), isFalse);
    expect(service.enabled('reports'), isFalse);

    var userScopeDisposed = 0;
    service.registerUserScopeDisposer(() async {
      userScopeDisposed += 1;
    });

    var featureDisposed = 0;
    service.register(
      NimvelloFeature(
        id: 'exports',
        name: 'Exports',
        disposers: [
          () async {
            featureDisposed += 1;
          },
        ],
      ),
    );

    service.enable('exports');
    await service.flushUserScope();
    expect(service.enabled('exports'), isFalse);
    expect(userScopeDisposed, 1);
    expect(featureDisposed, 1);
  });

  test('feature service accepts an injected permission resolver without a registered PermissionService', () {
    final service = FeatureService(
      permissionCheck: (permission) => permission == 'reports.view',
    );
    service.register(
      const NimvelloFeature(
        id: 'reports',
        name: 'Reports',
        permission: 'reports.view',
      ),
    );
    service.register(
      const NimvelloFeature(
        id: 'billing',
        name: 'Billing',
        permission: 'billing.view',
      ),
    );
    service.enable('reports');
    service.enable('billing');

    expect(service.canAccess('reports'), isTrue);
    expect(service.canAccess('billing'), isFalse);
  });

  test(
    'storage json helpers round-trip maps and ignore invalid json',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();

      await storage.setJson('profile', {
        'name': 'Admin',
        'roles': ['admin'],
      });

      expect(storage.getJson('profile'), {
        'name': 'Admin',
        'roles': ['admin'],
      });

      await storage.setJson('list', ['not', 'a', 'map']);
      expect(() => storage.getJson('list'), throwsA(isA<StorageException>()));

      await storage.set('broken', '{nope');
      expect(() => storage.getJson('broken'), throwsA(isA<StorageException>()));
    },
  );

  test('paginated data parses Laravel pagination meta', () {
    final page = PaginatedData<int>.fromJson({
      'data': [1, 2],
      'meta': {'current_page': 1, 'last_page': 2, 'per_page': 2, 'total': 4},
    }, (value) => value! as int);

    expect(page.hasMore, isTrue);
    expect(page.total, 4);
  });

  test(
    'notification service exposes core state and local adapter methods',
    () async {
      final repository = InMemoryNotificationRepository([
        AppNotification(
          id: 'one',
          type: 'users.created',
          title: 'User created',
          body: 'A user was created',
          createdAt: DateTime.parse('2026-06-24T10:30:00Z'),
        ),
      ]);
      final pushAdapter = NoopPushAdapter(
        permissionGranted: true,
        token: 'push-token',
      );
      final localAdapter = InMemoryLocalNotificationAdapter();
      final auth = await _authService();
      final permission = AuthPermissionService(auth: auth);
      final feature = FeatureService(permissionCheck: permission.can);
      const notificationConfig = NotificationConfig(
        provider: PushProvider.none,
      );
      final service = NimvelloNotify(
        repository: repository,
        pushAdapter: pushAdapter,
        localAdapter: localAdapter,
        auth: auth,
        feature: feature,
        permission: permission,
        nav: NimvelloNav(),
        config: notificationConfig,
      );

      await service.initForUser();

      expect(service.initialized.value, isTrue);
      expect(service.permissionGranted.value, isTrue);
      expect(service.pushToken.value, 'push-token');
      expect(service.notifications, hasLength(1));
      expect(service.unreadCount.value, 1);
      expect(repository.registeredTokens.single['provider'], 'none');

      await service.showLocal(title: 'Saved', body: 'Done');
      await service.scheduleLocal(
        id: 'reminder_1',
        title: 'Reminder',
        body: 'Submit',
        dateTime: DateTime.now().add(const Duration(hours: 1)),
      );

      expect(localAdapter.shown, hasLength(1));
      expect(localAdapter.scheduled, contains('reminder_1'));

      await service.markAsRead('one');
      expect(service.unreadCount.value, 0);
      expect(service.notifications.single.isRead, isTrue);

      await service.cancelLocal('reminder_1');
      expect(localAdapter.scheduled, isEmpty);

      await service.disposeForUser();
      expect(service.initialized.value, isFalse);
      expect(repository.unregisteredTokens, ['push-token']);
    },
  );

  test('a server that refuses to unregister keeps no push token', () async {
    final push = _RecordingPushAdapter();
    final auth = await _authService();
    final permission = AuthPermissionService(auth: auth);
    final service = NimvelloNotify(
      repository: _RefusingNotificationRepository(),
      pushAdapter: push,
      localAdapter: InMemoryLocalNotificationAdapter(),
      auth: auth,
      feature: FeatureService(permissionCheck: permission.can),
      permission: permission,
      nav: NimvelloNav(),
      config: const NotificationConfig(provider: PushProvider.none),
    );
    await service.initForUser();

    await expectLater(service.disposeForUser(), throwsA(isA<ApiException>()));

    expect(push.deleted, isTrue);
    expect(push.disposed, isTrue);
    expect(service.initialized.value, isFalse);
  });

  test('a session that ends during its setup is not set up', () async {
    final repository = _SlowNotificationRepository();
    final auth = await _authService();
    final permission = AuthPermissionService(auth: auth);
    final service = NimvelloNotify(
      repository: repository,
      pushAdapter: NoopPushAdapter(),
      localAdapter: InMemoryLocalNotificationAdapter(),
      auth: auth,
      feature: FeatureService(permissionCheck: permission.can),
      permission: permission,
      nav: NimvelloNav(),
      config: const NotificationConfig(provider: PushProvider.none),
    );
    final setup = service.initForUser();
    await repository.asked.future;
    await service.disposeForUser();
    repository.answer.complete([
      AppNotification(
        id: 'one',
        type: 'users.created',
        title: 'For the last user',
        body: 'Private',
        createdAt: DateTime(2026, 1, 1),
      ),
    ]);
    await setup;
    expect(service.initialized.value, isFalse);
    expect(service.notifications, isEmpty);
    expect(service.unreadCount.value, 0);

    await service.initForUser();
    expect(service.initialized.value, isTrue);
  });

  test(
    'auth lifecycle initializes and disposes notifications when configured',
    () async {
      var requestIndex = 0;
      final api = await _apiService((options) {
        requestIndex += 1;
        if (requestIndex == 1) {
          return _jsonResponse(200, {
            'success': true,
            'data': {
              'token': 'auth-token',
              'user': {
                'id': 7,
                'name': 'Admin',
                'email': 'admin@example.test',
                'permissions': ['notifications.view'],
                'features': ['notifications'],
              },
            },
          });
        }
        return _jsonResponse(200, {'success': true, 'data': []});
      });
      final storage = await _storage();
      final repository = InMemoryNotificationRepository();
      // Declared before `auth` so the login hook below can close over it —
      // it is only invoked once login() runs, by which point `notify` has
      // already been assigned below, making this deterministic.
      late final NotificationService notify;
      final auth = await AuthService(
        api: api,
        storage: storage,
        config: const AuthConfig(),
        onLoginSuccess: (user) async {
          await notify.initForUser();
        },
      ).init();
      final permission = AuthPermissionService(auth: auth);
      final feature = FeatureService(permissionCheck: permission.can);
      const notificationConfig = NotificationConfig(
        provider: PushProvider.none,
        requestPermissionAfterLogin: true,
      );
      final nav = NimvelloNav();
      notify = NimvelloNotify(
        repository: repository,
        pushAdapter: NoopPushAdapter(
          permissionGranted: true,
          token: 'push-token',
        ),
        localAdapter: InMemoryLocalNotificationAdapter(),
        auth: auth,
        feature: feature,
        permission: permission,
        nav: nav,
        config: notificationConfig,
      );
      final lifecycle = LifecycleRegistry();
      final coordinator = LogoutCoordinator(
        lifecycle: lifecycle,
        auth: auth,
        nav: nav,
        logoutRedirectRoute: '/login',
      );
      auth.attachLogoutCoordinator(coordinator);

      Get.put<AuthService>(auth);
      Get.put<NotificationService>(notify);
      Get.put<ApiClient>(api);
      Get.put<LifecycleRegistry>(lifecycle);
      Get.put<LogoutCoordinator>(coordinator);

      // Mirrors boot(): dispose notifications for the logged-out user via
      // the Phase-1 logout-hook lifecycle, not AuthService itself.
      lifecycle.register(
        LogoutHook(
          onBeforeLogout: () async {
            if (!Get.isRegistered<NotificationService>()) return;
            await Get.find<NotificationService>().disposeForUser();
          },
        ),
      );

      Nimvello.config = const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
        notifications: notificationConfig,
      );

      await Nimvello.login({
        'email': 'admin@example.test',
        'password': 'secret',
      });

      expect(auth.check, isTrue);
      expect(notify.initialized.value, isTrue);
      expect(repository.registeredTokens.single['token'], 'push-token');

      await Nimvello.logout();

      expect(auth.check, isFalse);
      expect(notify.initialized.value, isFalse);
      expect(repository.unregisteredTokens, ['push-token']);
    },
  );

  test('logout coordinator is idempotent and clears local session after remote failure', () async {
    var logoutRequests = 0;
    final api = await _apiService((options) {
      logoutRequests += 1;
      return _jsonResponse(500, {'message': 'Server unavailable'});
    });
    final storage = await _storage();
    await storage.setToken('auth-token');
    await storage.setJson('velora.auth.user', {
      'id': 7,
      'name': 'Admin',
      'email': 'admin@example.test',
    });
    final lifecycle = LifecycleRegistry();
    final auth = await AuthService(
      api: api,
      storage: storage,
      config: const AuthConfig(),
    ).init();
    final coordinator = LogoutCoordinator(
      lifecycle: lifecycle,
      auth: auth,
      nav: NimvelloNav(),
      logoutRedirectRoute: '/login',
    );
    auth.attachLogoutCoordinator(coordinator);

    Get.put<AuthService>(auth);
    Get.put<ApiClient>(api);
    Get.put<LogoutCoordinator>(coordinator);
    Get.put<LifecycleRegistry>(lifecycle);
    Nimvello.config = const NimvelloConfig(
      appName: 'Test',
      apiBaseUrl: 'https://example.test',
      auth: AuthConfig(logoutRedirectRoute: '/login'),
      notifications: NotificationConfig(enabled: false),
    );

    expect(auth.check, isTrue);

    await Future.wait([auth.logout(), Nimvello.logout()]);

    expect(logoutRequests, 1);
    expect(auth.check, isFalse);
    expect(auth.isLoggingOut, isFalse);
    expect(auth.state.value, SessionState.guest);
    expect(await storage.getToken(), isNull);
    expect(storage.getJson('velora.auth.user'), isNull);
  });
  testWidgets('logout clears the session while the guest route stays mounted', (
    tester,
  ) async {
    final storage = FakeStorage();
    await storage.setToken('auth-token');
    await storage.setJson('velora.auth.user', {
      'id': 7,
      'name': 'Admin',
      'email': 'admin@example.test',
    });
    await Nimvello.testBoot(storage: storage);
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = _FakeAdapter((
      options,
    ) {
      expect(options.path, '/auth/logout');
      expect(options.headers['Authorization'], 'Bearer auth-token');
      return _jsonResponse(200, {});
    });
    await tester.pumpWidget(
      WidgetsApp(
        navigatorKey: Get.key,
        color: const Color(0xff000000),
        home: const Text('Dashboard'),
        routes: {'/login': (_) => const Text('Sign in')},
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
      ),
    );

    final logout = Nimvello.logout();
    await tester.pumpAndSettle();

    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
    expect(Nimvello.auth.state.value, SessionState.guest);
    expect(await storage.getToken(), isNull);
    expect(storage.getJson('velora.auth.user'), isNull);
    await logout;
  });

  test('a token that expired before boot ends the session after it', () async {
    final storage = FakeStorage();
    await storage.setToken('auth-token');
    await storage.setJson('velora.auth.user', {'id': 7, 'name': 'Admin'});
    final plugin = _RequestPlugin();
    await Nimvello.testBoot(storage: storage, plugins: [plugin]);

    expect(plugin.error?.statusCode, 401);
    expect(plugin.error?.sessionEnded, isFalse);
    expect(Nimvello.auth.check, isTrue);

    await expectLater(
      Nimvello.api.get<Object?>('/posts'),
      throwsA(isA<ApiException>().having((e) => e.sessionEnded, 'ended', true)),
    );
    await Nimvello.auth.logout();
    expect(Nimvello.auth.check, isFalse);
    expect(plugin.loggedOut, isTrue);
    expect(await storage.getToken(), isNull);
  });

  testWidgets('an expired token leads to login and names the open page', (
    tester,
  ) async {
    final storage = FakeStorage();
    await storage.setToken('auth-token');
    await storage.setJson('velora.auth.user', {'id': 7, 'name': 'Admin'});
    final feedback = _RecordingFeedback();
    await Nimvello.testBoot(storage: storage, feedback: feedback);
    final requests = <String>[];
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = _FakeAdapter((
      options,
    ) {
      requests.add(options.path);
      return _jsonResponse(401, {'message': 'Unauthenticated.'});
    });
    Object? loginArguments;
    await tester.pumpWidget(
      WidgetsApp(
        navigatorKey: Get.key,
        color: const Color(0xff000000),
        initialRoute: '/',
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (context, _, _) {
            if (settings.name == '/login') loginArguments = settings.arguments;
            return Text('page ${settings.name}');
          },
        ),
      ),
    );
    Nimvello.nav.to<void>('/posts/7');
    await tester.pumpAndSettle();

    final controllers = [_RequestController(), _RequestController()];
    for (final controller in controllers) {
      unawaited(controller.load());
    }
    await tester.pumpAndSettle();

    expect(find.text('page /login'), findsOneWidget);
    expect(find.text('page /posts/7'), findsNothing);
    expect((loginArguments! as SessionExpired).from, '/posts/7');
    expect(Nimvello.auth.check, isFalse);
    expect(await storage.getToken(), isNull);
    expect(requests, ['/posts', '/posts']);
    expect(feedback.errors, isEmpty);
    expect(controllers.first.error.value, isNotEmpty);

    // Another user must not get what the last one passed to a page.
    Nimvello.actingAs(const AuthUser(id: 7, name: 'Admin'));
    await storage.setToken('auth-token-2');
    Nimvello.nav.to<void>('/posts/7', arguments: 'draft');
    await tester.pumpAndSettle();
    unawaited(controllers.first.load());
    await tester.pumpAndSettle();
    expect((loginArguments! as SessionExpired).from, isNull);
  });

  test('auth guard fails closed when Nimvello is not booted', () {
    // No AuthService registered → fail closed by default (redirect).
    expect(const NimvelloAuthGuard().redirect('/dashboard'), '/login');
  });

  test('auth guard allows unbooted navigation only when opted in', () {
    expect(
      const NimvelloAuthGuard(allowWhenUnbooted: true).redirect('/dashboard'),
      isNull,
    );
  });

  test('auth guard fails closed for unauthenticated users', () async {
    final auth = await _authService();
    Get.put<AuthService>(auth);
    Get.put<NimvelloConfig>(
      const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
        auth: AuthConfig(logoutRedirectRoute: '/login'),
      ),
    );

    expect(const NimvelloAuthGuard().redirect('/dashboard'), '/login');

    auth.isAuthenticated.value = true;
    expect(const NimvelloAuthGuard().redirect('/dashboard'), isNull);
  });

  test(
    'auth guard falls back to fallbackRoute when config is missing',
    () async {
      // Booted (AuthService present) but config unavailable → must still deny.
      Get.put<AuthService>(await _authService());
      expect(
        const NimvelloAuthGuard(fallbackRoute: '/signin')
            .redirect('/dashboard'),
        '/signin',
      );
    },
  );

  test('storage never stores the token in plaintext by default', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService().init();
    await storage.setToken('secret-token');

    // Round-trips via the secure enclave...
    expect(await storage.getToken(), 'secret-token');
    // ...and leaves nothing in plaintext SharedPreferences.
    expect(storage.get<String>('velora.auth.token'), isNull);
    expect(storage.allowInsecureFallback, isFalse);
  });

  test(
    'storage rethrows when secure storage fails and fallback is off',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService(
        secureStorage: _ThrowingSecureStorage(),
      ).init();

      await expectLater(storage.setToken('secret-token'), throwsA(anything));
      // Nothing was written to plaintext prefs.
      expect(storage.get<String>('velora.auth.token'), isNull);
    },
  );

  test('boot registers plugins and exposes them for introspection', () async {
    SharedPreferences.setMockInitialValues({});
    final plugin = _FakePlugin();
    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
        notifications: NotificationConfig(
          enabled: false,
          provider: PushProvider.none,
        ),
      ),
      plugins: [plugin],
    );

    expect(Nimvello.plugin<_FakePlugin>(), same(plugin));
    expect(Nimvello.plugins, [plugin]);
    expect(Get.isRegistered<_FakeService>(), isTrue);
    expect(plugin.registered, isTrue);

    await Nimvello.logout();

    expect(plugin.loggedOut, isTrue);
  });

  test('boot rejects a second plugin registered under the same name', () async {
    SharedPreferences.setMockInitialValues({});

    await expectLater(
      Nimvello.boot(
        config: const NimvelloConfig(
          appName: 'Test',
          apiBaseUrl: 'https://example.test',
          notifications: NotificationConfig(
            enabled: false,
            provider: PushProvider.none,
          ),
        ),
        plugins: [_FakePlugin(), _FakePlugin()],
      ),
      throwsArgumentError,
    );
  });

  test('boot supports lazy registration via NimvelloContext.lazyPut', () async {
    SharedPreferences.setMockInitialValues({});
    final plugin = _LazyFakePlugin();

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
        notifications: NotificationConfig(
          enabled: false,
          provider: PushProvider.none,
        ),
      ),
      plugins: [plugin],
    );

    expect(Get.isRegistered<_LazyFakeService>(), isTrue);
    expect(plugin.built, isFalse);

    final instance = Get.find<_LazyFakeService>();

    expect(plugin.built, isTrue);
    expect(instance, isA<_LazyFakeService>());
  });

  test('boot wires a custom localAdapter into NimvelloNotify', () async {
    SharedPreferences.setMockInitialValues({});
    final fakeLocalAdapter = _FakeLocalNotificationAdapter();

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
        notifications: NotificationConfig(
          enabled: true,
          provider: PushProvider.none,
        ),
      ),
      localAdapter: fakeLocalAdapter,
    );

    // One registration, under the contract.
    expect(Get.find<NotificationService>(), same(Nimvello.notify));
    expect(Nimvello.notify, isA<NimvelloNotify>());
    expect(Get.isRegistered<NimvelloNotify>(), isFalse);

    await Nimvello.notify.initForUser();
    await Nimvello.notify.showLocal(title: 'Hello', body: 'World');
    await Nimvello.notify.scheduleLocal(
      id: 'reminder_1',
      title: 'Reminder',
      body: 'Submit',
      dateTime: DateTime.now().add(const Duration(hours: 1)),
    );

    expect(fakeLocalAdapter.initCalled, isTrue);
    expect(fakeLocalAdapter.shownTitles, ['Hello']);
    expect(fakeLocalAdapter.scheduledIds, contains('reminder_1'));

    await Nimvello.notify.cancelLocal('reminder_1');
    expect(fakeLocalAdapter.cancelledIds, contains('reminder_1'));
  });

  test('boot uses the adapters among its plugins', () async {
    SharedPreferences.setMockInitialValues({});
    final local = _LocalAdapterPlugin();
    final push = _PushAdapterPlugin();
    Future<void> boot({PushAdapter? pushAdapter}) => Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
      ),
      pushAdapter: pushAdapter,
      plugins: [_FakePlugin(), local, push],
    );

    await boot();
    expect((Nimvello.notify as NimvelloNotify).localAdapter, same(local));
    expect((Nimvello.notify as NimvelloNotify).pushAdapter, same(push));
    expect(Nimvello.plugins, hasLength(3));

    await Nimvello.reset();
    final named = NoopPushAdapter();
    await boot(pushAdapter: named);
    expect((Nimvello.notify as NimvelloNotify).pushAdapter, same(named));
  });

  test('an adapter that fails to start does not stop the rest', () async {
    final auth = await _authService();
    final permission = AuthPermissionService(auth: auth);
    final service = NimvelloNotify(
      repository: InMemoryNotificationRepository([
        AppNotification(
          id: 'one',
          type: 'users.created',
          title: 'User created',
          body: 'A user was created',
          createdAt: DateTime(2026, 1, 1),
        ),
      ]),
      pushAdapter: _BrokenPushAdapter(),
      localAdapter: InMemoryLocalNotificationAdapter(),
      auth: auth,
      feature: FeatureService(permissionCheck: permission.can),
      permission: permission,
      nav: NimvelloNav(),
      config: const NotificationConfig(provider: PushProvider.none),
    );

    await service.initForUser();

    expect(service.initialized.value, isTrue);
    expect(service.notifications, hasLength(1));
    expect(service.pushToken.value, isNull);
  });

  test('storage insecure fallback persists token to prefs when opted in', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService(
      secureStorage: _ThrowingSecureStorage(),
      allowInsecureFallback: true,
    ).init();

    // Secure storage throws → the token round-trips through SharedPreferences.
    await storage.setToken('secret-token');
    expect(storage.get<String>('velora.auth.token'), 'secret-token');
    expect(await storage.getToken(), 'secret-token');
  });

  test(
    'setSecure/getSecure/removeSecure round-trip without plaintext prefs',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService().init();

      await storage.setSecure('api_key', 'k_123');
      expect(await storage.getSecure('api_key'), 'k_123');
      expect(storage.get<String>('api_key'), isNull);

      await storage.removeSecure('api_key');
      expect(await storage.getSecure('api_key'), isNull);
    },
  );

  test('setSecure/getSecure/removeSecure rethrow when secure storage fails and fallback is off', () async {
    SharedPreferences.setMockInitialValues({'api_key': 'stale'});
    final storage = await StorageService(
      secureStorage: _ThrowingSecureStorage(),
    ).init();

    await expectLater(storage.setSecure('api_key', 'k_123'), throwsA(anything));
    expect(storage.get<String>('api_key'), 'stale');

    await expectLater(storage.getSecure('api_key'), throwsA(anything));
    // Failed fail-closed read purges stale plaintext copy.
    expect(storage.get<String>('api_key'), isNull);

    await expectLater(storage.removeSecure('api_key'), throwsA(anything));
  });

  test(
    'setSecure/getSecure fall back to prefs when allowInsecureFallback is true',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService(
        secureStorage: _ThrowingSecureStorage(),
        allowInsecureFallback: true,
      ).init();

      await storage.setSecure('api_key', 'k_123');
      expect(storage.get<String>('api_key'), 'k_123');
      expect(await storage.getSecure('api_key'), 'k_123');

      await expectLater(storage.removeSecure('api_key'), throwsA(anything));
      expect(storage.get<String>('api_key'), isNull);
    },
  );

  test(
    'FakeStorage supports setSecure, getSecure, removeSecure, and clear',
    () async {
      final storage = FakeStorage();
      await storage.setToken('tok');
      await storage.set('plain', 'v');
      await storage.setSecure('pin', '1234');

      expect(await storage.getSecure('pin'), '1234');
      expect(storage.get<String>('pin'), isNull);

      await storage.removeSecure('pin');
      expect(await storage.getSecure('pin'), isNull);

      await storage.setSecure('pin', '5678');
      await storage.clear();
      expect(await storage.getSecure('pin'), '5678');
      expect(storage.get<String>('plain'), isNull);
      expect(await storage.getToken(), 'tok');
    },
  );
}

/// Secure-storage double whose operations always throw, to exercise the
/// plaintext-fallback / fail-closed branches of [StorageService].
class _ThrowingSecureStorage extends FlutterSecureStorage {
  const _ThrowingSecureStorage();

  Never _boom() => throw Exception('secure storage unavailable');

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _boom();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _boom();

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _boom();
}

/// Records every call made through it, proving [Nimvello.boot]'s `localAdapter`
/// parameter is actually threaded into the registered [NimvelloNotify]
/// instead of the hardcoded in-memory default.
class _FakeLocalNotificationAdapter implements LocalNotificationAdapter {
  bool initCalled = false;
  final List<String> shownTitles = [];
  final List<String> scheduledIds = [];
  final List<String> cancelledIds = [];

  @override
  Future<void> init() async {
    initCalled = true;
  }

  @override
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async {
    shownTitles.add(title);
  }

  @override
  Future<void> schedule({
    required String id,
    required String title,
    required String body,
    required DateTime dateTime,
    Map<String, dynamic> payload = const {},
  }) async {
    scheduledIds.add(id);
  }

  @override
  Future<void> cancel(String id) async {
    cancelledIds.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelledIds.add('*all*');
  }
}

class _LocalAdapterPlugin extends _FakeLocalNotificationAdapter
    implements NimvelloPlugin {
  @override
  String get name => 'local';

  @override
  Future<void> register(NimvelloContext context) async {}

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {}
}

class _PushAdapterPlugin extends NoopPushAdapter implements NimvelloPlugin {
  @override
  String get name => 'push';

  @override
  Future<void> register(NimvelloContext context) async {}

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {}
}

class _BrokenPushAdapter extends NoopPushAdapter {
  @override
  Future<void> init() async => throw StateError('No Firebase app');
}

class _FakeService {}

class _FakePlugin extends NimvelloPlugin {
  bool registered = false;
  bool loggedOut = false;

  @override
  String get name => 'fake_plugin';

  @override
  Future<void> register(NimvelloContext context) async {
    context.put<_FakeService>(_FakeService());
    context.onBeforeLogout(() async {
      loggedOut = true;
    });
    registered = true;
  }
}

/// Sends a request that the server refuses while the app boots.
class _RequestPlugin extends NimvelloPlugin {
  ApiException? error;
  bool loggedOut = false;

  @override
  String get name => 'request_plugin';

  @override
  Future<void> register(NimvelloContext context) async {
    final api = context.find<ApiHttpClient>();
    api.dio.httpClientAdapter = _FakeAdapter(
      (_) => _jsonResponse(401, {'message': 'Unauthenticated.'}),
    );
    context.onBeforeLogout(() async {
      loggedOut = true;
    });
    try {
      await api.get<Object?>('/config');
    } on ApiException catch (e) {
      error = e;
    }
  }
}

class _RefusingNotificationRepository extends InMemoryNotificationRepository {
  @override
  Future<void> unregisterDeviceToken({required String token}) async =>
      throw const ApiException(message: 'Unauthenticated.', statusCode: 401);
}

class _SlowNotificationRepository extends InMemoryNotificationRepository {
  final asked = Completer<void>();
  final answer = Completer<List<NotificationPayload>>();

  @override
  Future<List<NotificationPayload>> index() {
    if (!asked.isCompleted) asked.complete();
    return answer.future;
  }
}

class _RecordingPushAdapter extends NoopPushAdapter {
  _RecordingPushAdapter() : super(permissionGranted: true, token: 'push-token');

  bool deleted = false;

  @override
  Future<void> deleteToken() async => deleted = true;
}

class _LazyFakeService {}

class _LazyFakePlugin extends NimvelloPlugin {
  bool built = false;

  @override
  String get name => 'lazy_fake_plugin';

  @override
  Future<void> register(NimvelloContext context) async {
    context.lazyPut<_LazyFakeService>(() {
      built = true;
      return _LazyFakeService();
    });
  }
}

Future<AuthService> _authService() async {
  final api = await _apiService((_) => _jsonResponse(200, {'success': true}));
  final storage = await _storage();
  return AuthService(
    api: api,
    storage: storage,
    config: const AuthConfig(),
  ).init();
}

Future<NimvelloApiService> _apiService(
  FutureOr<ResponseBody> Function(RequestOptions options) handler, {
  String? token,
}) async {
  final storage = await _storage();
  if (token != null) {
    await storage.setToken(token);
  }
  final api = NimvelloApiService(
    config: const NimvelloConfig(
      appName: 'Test',
      apiBaseUrl: 'https://example.test',
    ),
    storage: storage,
  );
  api.dio.httpClientAdapter = _FakeAdapter(handler);
  return api;
}

Future<StorageService> _storage() async {
  SharedPreferences.setMockInitialValues({});
  return StorageService().init();
}

ResponseBody _jsonResponse(int statusCode, Object? body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

class _RequestController extends NimvelloController {
  Future<void> load() => run(() => Nimvello.api.get<Object?>('/posts'));
}

class _RecordingFeedback implements FeedbackPresenter {
  final errors = <String>[];

  @override
  void success(String message) {}

  @override
  Future<bool> confirm(ConfirmationRequest request) async => false;

  @override
  void error(String message) => errors.add(message);
}

class _FakeAdapter implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions options) handler;

  _FakeAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
