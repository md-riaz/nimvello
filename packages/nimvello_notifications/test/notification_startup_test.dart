import 'dart:async';

import 'package:dio/dio.dart' as dio;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

void main() {
  tearDown(Nimvello.reset);

  Future<FakeStorage> signedInStorage() async {
    final storage = FakeStorage();
    await storage.setToken('token');
    await storage.setJson('velora.auth.user', {'id': 1, 'name': 'Ada'});
    return storage;
  }

  const config = NimvelloConfig(
    appName: 'Test',
    apiBaseUrl: 'http://localhost:1',
  );

  testWidgets('boot returns while the network and a permission never answer', (
    tester,
  ) async {
    final push = _Push(permission: Completer<bool>().future);
    final plugin = _Plugin(after: Completer<void>().future);
    var taskRan = false;

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [
        NimvelloNotificationsPlugin(pushAdapter: push),
        plugin,
      ],
      interceptors: [_NeverAnswers()],
      afterFirstFrame: [() async => taskRan = true],
    );

    expect(Nimvello.auth.check, isTrue);
    expect(plugin.registered, isTrue);
    expect(push.inits, 0, reason: 'nothing starts before the first frame');
    expect(push.prompts, 0);
    expect(plugin.afterCalls, 0);
    expect(taskRan, isFalse);

    var ready = false;
    unawaited(Nimvello.ready.then((_) => ready = true));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(push.prompts, 1);
    expect(plugin.afterCalls, 1);
    expect(taskRan, isTrue);
    expect(ready, isFalse, reason: 'the permission prompt is still open');
  });

  testWidgets('a logout stops a start of notifications that is in flight', (
    tester,
  ) async {
    final permission = Completer<bool>();
    final push = _Push(permission: permission.future);

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [NimvelloNotificationsPlugin(pushAdapter: push)],
      interceptors: [_Answers()],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(push.prompts, 1);

    var loggedOut = false;
    unawaited(Nimvello.logout().then((_) => loggedOut = true));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 6));
    }
    expect(loggedOut, isTrue);

    permission.complete(true);
    await tester.pump();
    await Nimvello.ready;

    expect(NimvelloNotifications.notify.initialized.value, isFalse);
    expect(NimvelloNotifications.notify.permissionGranted.value, isFalse);
    expect(NimvelloNotifications.notify.pushToken.value, isNull);
    expect(push.tokenReads, 0);
  });

  testWidgets('a login during the start does not start notifications twice', (
    tester,
  ) async {
    final permission = Completer<bool>();
    final push = _Push(permission: permission.future);

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [NimvelloNotificationsPlugin(pushAdapter: push)],
      interceptors: [_Answers()],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    var joined = false;
    unawaited(
      NimvelloNotifications.notify.initForUser().then((_) => joined = true),
    );
    await tester.pump();
    expect(joined, isFalse);

    permission.complete(true);
    await tester.pumpAndSettle();
    await Nimvello.ready;

    expect(joined, isTrue);
    expect(push.inits, 1);
    expect(push.prompts, 1);
    expect(push.tokenReads, 1);
  });

  testWidgets('reset during the start is safe', (tester) async {
    final permission = Completer<bool>();
    final push = _Push(permission: permission.future);
    final after = Completer<void>();

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [
        NimvelloNotificationsPlugin(pushAdapter: push),
        _Plugin(after: after.future),
      ],
      interceptors: [_Answers()],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final ready = Nimvello.ready;

    await Nimvello.reset();
    await ready;
    permission.complete(true);
    after.completeError(StateError('late'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(push.tokenReads, 0);
  });
}

class _Push extends NoopPushAdapter {
  _Push({required this.permission});

  final Future<bool> permission;
  int inits = 0;
  int prompts = 0;
  int tokenReads = 0;

  @override
  Future<void> init() async => inits++;

  @override
  Future<bool> requestPermission() {
    prompts++;
    return permission;
  }

  @override
  Future<String?> getToken() async {
    tokenReads++;
    return 'push-token';
  }
}

class _Plugin extends NimvelloPlugin {
  _Plugin({this.after});

  final Future<void>? after;
  bool registered = false;
  int afterCalls = 0;

  @override
  String get name => 'plugin';

  @override
  Future<void> register(NimvelloContext context) async => registered = true;

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {
    afterCalls++;
    await after;
  }
}

class _NeverAnswers extends ApiInterceptor {
  @override
  void onRequest(
    dio.RequestOptions options,
    dio.RequestInterceptorHandler handler,
  ) {}
}

class _Answers extends ApiInterceptor {
  @override
  void onRequest(
    dio.RequestOptions options,
    dio.RequestInterceptorHandler handler,
  ) => handler.resolve(
    dio.Response(
      requestOptions: options,
      statusCode: 200,
      data: <String, dynamic>{'data': <Object>[]},
    ),
  );
}
