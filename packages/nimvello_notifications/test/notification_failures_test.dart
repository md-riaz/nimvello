import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';
import 'package:nimvello_notifications/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  late _Repository repository;
  late _Push push;

  Future<NimvelloNotify> service() async {
    repository = _Repository();
    push = _Push();
    await Nimvello.testBoot();
    return NimvelloNotify(
      repository: repository,
      pushAdapter: push,
      localAdapter: _Local(),
      auth: Get.find<AuthService>(),
      feature: Nimvello.feature,
      permission: Nimvello.permission,
      nav: Nimvello.nav,
      config: const NotificationConfig(),
    );
  }

  test('a failed fetch throws and keeps the list', () async {
    final notify = await service();
    await notify.fetch();
    repository.error = const ApiException(
      message: 'Offline',
      isConnectionError: true,
    );

    await expectLater(notify.fetch(), throwsA(isA<NetworkFailure>()));

    expect(notify.notifications, hasLength(1));
    expect(notify.lastFailure.value, isNull, reason: 'the caller has it');
  });

  test('an action on the device that fails throws a typed failure', () async {
    final notify = await service();

    await expectLater(
      notify.showLocal(title: 'T', body: 'B'),
      throwsA(isA<UnexpectedFailure>()),
    );
  });

  test('initForUser completes and reports each failure', () async {
    final notify = await service();
    repository.error = const ServerFailure('down');
    push.failsToStart = true;
    final reported = <NotificationOperation>[];
    final subscription = notify.lastFailure.listen(
      (failure) => reported.add(failure!.operation),
    );
    addTearDown(subscription.cancel);

    await notify.initForUser();

    expect(notify.initialized.value, isTrue);
    expect(reported, [
      NotificationOperation.start,
      NotificationOperation.fetch,
    ]);
    expect(notify.lastFailure.value!.failure, isA<ServerFailure>());
  });

  test('an unregistered device token is reported', () async {
    final notify = await service();
    repository.error = const ServerFailure('down');

    expect(await notify.requestPermission(), isTrue);
    expect(notify.lastFailure.value, isNull, reason: 'no user yet');
    await expectLater(
      notify.registerDeviceToken(),
      throwsA(isA<ServerFailure>()),
    );
  });

  test('a failed logout step is reported and the rest still runs', () async {
    final notify = await service();
    await notify.initForUser();
    repository.error = const ServerFailure('down');

    await notify.disposeForUser();

    expect(push.deleted, isTrue);
    expect(notify.pushToken.value, isNull);
    expect(notify.lastFailure.value!.operation, NotificationOperation.signOut);
  });

  test('an error of the message stream is reported', () async {
    final notify = await service();
    await notify.initForUser();

    push.messages.addError(const FormatException('bad'));
    await Future<void>.delayed(Duration.zero);

    expect(notify.lastFailure.value!.operation, NotificationOperation.listen);
  });

  test('an answer that is no list is a failure', () async {
    final api = FakeApiClient()
      ..reply('GET', '/notifications', {'message': 'nope'});
    final remote = NotificationRemoteDataSource(
      api: api,
      config: const NotificationConfig(),
    );

    await expectLater(remote.index(), throwsA(isA<ApiException>()));
  });

  test('the fake fails like the service', () async {
    final notify = FakeNotificationService(
      failure: const NetworkFailure('off'),
    );

    await notify.initForUser();

    expect(notify.lastFailure.value!.failure, isA<NetworkFailure>());
    await expectLater(notify.fetch(), throwsA(isA<NetworkFailure>()));
    await expectLater(notify.markAllAsRead(), throwsA(isA<NetworkFailure>()));
  });

  test('a replacement that throws does not fail login or logout', () async {
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    await Nimvello.testBoot(
      plugins: [NimvelloNotificationsPlugin(service: _ThrowingNotify())],
      authDriver: FakeAuthDriver(),
      config: const NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'http://localhost',
      ),
    );
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previous);

    await Nimvello.login('credentials');
    await Nimvello.logout();
    FlutterError.onError = previous;

    expect(errors.map((error) => error.library).toSet(), {
      'nimvello notifications',
    });
    expect(errors, hasLength(2));
  });
}

class _Repository extends FakeNotificationRepository {
  _Repository()
    : super([
        AppNotification(
          id: '1',
          type: 'test',
          title: 'T',
          body: 'B',
          createdAt: DateTime(2026),
        ),
      ]);

  Exception? error;

  void _fail() {
    if (error case final error?) throw error;
  }

  @override
  Future<List<NotificationPayload>> index() async {
    _fail();
    return super.index();
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String provider,
    required String platform,
  }) async => _fail();

  @override
  Future<void> unregisterDeviceToken({required String token}) async => _fail();
}

class _Push extends NoopPushAdapter {
  _Push() : super(permissionGranted: true, token: 'token');

  final messages = StreamController<PushMessage>.broadcast();
  bool failsToStart = false;
  bool deleted = false;

  @override
  Stream<PushMessage> get onMessage => messages.stream;

  @override
  Future<void> init() async {
    if (failsToStart) throw Exception('not set up');
  }

  @override
  Future<void> deleteToken() async => deleted = true;
}

class _Local extends FakeLocalNotificationAdapter {
  @override
  Future<void> show({
    String? id,
    required String title,
    required String body,
    Map<String, dynamic> payload = const {},
    List<LocalNotificationAction> actions = const [],
    bool silent = false,
  }) async => throw Exception('no channel');
}

class _ThrowingNotify extends FakeNotificationService {
  @override
  Future<void> initForUser({bool prompt = true}) async => throw Exception('no');

  @override
  Future<void> disposeForUser() async => throw Exception('no');
}
