import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Nimvello.reset);

  test(
    'notification service exposes core state and local adapter methods',
    () async {
      final repository = FakeNotificationRepository([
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
      final localAdapter = FakeLocalNotificationAdapter();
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
      localAdapter: FakeLocalNotificationAdapter(),
      auth: auth,
      feature: FeatureService(permissionCheck: permission.can),
      permission: permission,
      nav: NimvelloNav(),
      config: const NotificationConfig(provider: PushProvider.none),
    );
    await service.initForUser();

    await service.disposeForUser();

    expect(service.lastFailure.value!.operation, NotificationOperation.signOut);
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
      localAdapter: FakeLocalNotificationAdapter(),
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
      final tokenRequests = <String>[];
      final api = await _apiService((options) {
        if ('${options.data}'.contains('push-token')) {
          tokenRequests.add(options.method);
        }
        if (options.path == '/auth/login') {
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
      await Nimvello.boot(
        config: const NimvelloConfig(
          appName: 'Test',
          apiBaseUrl: 'https://example.test',
        ),
        storage: FakeStorage(),
        api: api,
        plugins: [
          NimvelloNotificationsPlugin(
            config: const NotificationConfig(provider: PushProvider.none),
            pushAdapter: NoopPushAdapter(
              permissionGranted: true,
              token: 'push-token',
            ),
            localAdapter: FakeLocalNotificationAdapter(),
          ),
        ],
        deferStartup: false,
      );

      await Nimvello.login({
        'email': 'admin@example.test',
        'password': 'secret',
      });

      expect(Nimvello.auth.check, isTrue);
      expect(NimvelloNotifications.notify.initialized.value, isTrue);
      expect(tokenRequests, ['POST']);

      await Nimvello.logout();

      expect(Nimvello.auth.check, isFalse);
      expect(NimvelloNotifications.notify.initialized.value, isFalse);
      expect(tokenRequests, ['POST', 'DELETE']);
    },
  );

  test('boot wires a custom localAdapter into NimvelloNotify', () async {
    final fakeLocalAdapter = _FakeLocalNotificationAdapter();

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
      ),
      storage: FakeStorage(),
      plugins: [
        NimvelloNotificationsPlugin(
          config: const NotificationConfig(provider: PushProvider.none),
          localAdapter: fakeLocalAdapter,
        ),
      ],
    );

    // One registration, under the contract.
    expect(Get.find<NotificationService>(), same(NimvelloNotifications.notify));
    expect(NimvelloNotifications.notify, isA<NimvelloNotify>());
    expect(Get.isRegistered<NimvelloNotify>(), isFalse);

    await NimvelloNotifications.notify.initForUser();
    await NimvelloNotifications.notify.showLocal(title: 'Hello', body: 'World');
    await NimvelloNotifications.notify.scheduleLocal(
      id: 'reminder_1',
      title: 'Reminder',
      body: 'Submit',
      dateTime: DateTime.now().add(const Duration(hours: 1)),
    );

    expect(fakeLocalAdapter.initCalled, isTrue);
    expect(fakeLocalAdapter.shownTitles, ['Hello']);
    expect(fakeLocalAdapter.scheduledIds, contains('reminder_1'));

    await NimvelloNotifications.notify.cancelLocal('reminder_1');
    expect(fakeLocalAdapter.cancelledIds, contains('reminder_1'));
  });

  test('boot uses the adapters among its plugins', () async {
    final local = _LocalAdapterPlugin();
    final push = _PushAdapterPlugin();
    Future<void> boot({PushAdapter? pushAdapter}) => Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
      ),
      storage: FakeStorage(),
      // The plugin comes first: it finds adapters that register after it.
      plugins: [
        NimvelloNotificationsPlugin(pushAdapter: pushAdapter),
        _FakePlugin(),
        local,
        push,
      ],
    );

    await boot();
    expect(
      (NimvelloNotifications.notify as NimvelloNotify).localAdapter,
      same(local),
    );
    expect(
      (NimvelloNotifications.notify as NimvelloNotify).pushAdapter,
      same(push),
    );
    expect(Nimvello.plugins, hasLength(4));

    await Nimvello.reset();
    final named = NoopPushAdapter();
    await boot(pushAdapter: named);
    expect(
      (NimvelloNotifications.notify as NimvelloNotify).pushAdapter,
      same(named),
    );
  });

  test('an adapter that fails to start does not stop the rest', () async {
    final auth = await _authService();
    final permission = AuthPermissionService(auth: auth);
    final service = NimvelloNotify(
      repository: FakeNotificationRepository([
        AppNotification(
          id: 'one',
          type: 'users.created',
          title: 'User created',
          body: 'A user was created',
          createdAt: DateTime(2026, 1, 1),
        ),
      ]),
      pushAdapter: _BrokenPushAdapter(),
      localAdapter: FakeLocalNotificationAdapter(),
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

class _RefusingNotificationRepository extends FakeNotificationRepository {
  @override
  Future<void> unregisterDeviceToken({required String token}) async =>
      throw const ApiException(message: 'Unauthenticated.', statusCode: 401);
}

class _SlowNotificationRepository extends FakeNotificationRepository {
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

class _FakeService {}

class _FakePlugin extends NimvelloPlugin {
  bool registered = false;
  bool loggedOut = false;

  @override
  String get name => 'fake_plugin';

  @override
  Future<void> register(NimvelloContext context) async {
    context.put<_FakeService>(_FakeService());
    context.onBeforeLogout(name, () async {
      loggedOut = true;
    });
    registered = true;
  }
}

class _TokenSession implements RequestSession {
  _TokenSession(this.token);

  final String token;

  @override
  bool get hasEnded => false;

  @override
  Future<String?> credential() async => token;

  @override
  Future<bool> reject(String credential) async => false;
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

Future<AuthService> _authService() async {
  final api = await _apiService((_) => _jsonResponse(200, {'success': true}));
  final storage = FakeStorage();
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
  final api = NimvelloApiService(
    config: const NimvelloConfig(
      appName: 'Test',
      apiBaseUrl: 'https://example.test',
    ),
    session: token == null ? null : () => _TokenSession(token),
  );
  api.dio.httpClientAdapter = _FakeAdapter(handler);
  return api;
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
