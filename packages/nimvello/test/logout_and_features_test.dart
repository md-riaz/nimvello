import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart' hide Response;
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  test('me() resyncs the feature flags and keeps those of the app', () async {
    final storage = FakeStorage();
    await storage.setToken('token');
    await storage.setJson('velora.auth.user', {
      'id': 1,
      'name': 'Ada',
      'features': ['old'],
    });
    await Nimvello.testBoot(storage: storage);
    Nimvello.feature.enable('beta');
    Nimvello.api.addInterceptor(
      _Answer({
        'user': {
          'id': 1,
          'name': 'Ada',
          'features': ['new'],
        },
      }),
    );

    await Nimvello.auth.me();

    expect(Nimvello.feature.enabled('new'), isTrue);
    expect(Nimvello.feature.enabled('old'), isFalse);
    expect(Nimvello.feature.enabled('beta'), isTrue);
  });

  test('a sync keeps the app flags and a logout does as asked', () async {
    final feature = FeatureService(permissionCheck: (_) => true)
      ..enable('beta')
      ..enable('dark', keepOnLogout: true);

    feature.syncFromUserFeatures(['reports']);
    expect([feature.enabled('beta'), feature.enabled('reports')], [true, true]);

    await feature.flushUserScope();
    expect(feature.enabled('beta'), isFalse);
    expect(feature.enabled('reports'), isFalse);
    expect(feature.enabled('dark'), isTrue);

    feature.disable('dark');
    expect(feature.enabled('dark'), isFalse);
  });

  testWidgets('a hanging or failing logout hook is reported and passed', (
    tester,
  ) async {
    final errors = <Object>[];
    final lifecycle = LifecycleRegistry()
      ..onHookError = (error, _) => errors.add(error);
    var reached = false;
    lifecycle
      ..register(
        LogoutHook(
          id: 'hanging',
          onBeforeLogout: () => Completer<void>().future,
        ),
      )
      ..register(
        LogoutHook(
          id: 'broken',
          onBeforeLogout: () async => throw StateError('broken'),
        ),
      )
      ..register(
        LogoutHook(id: 'next', onBeforeLogout: () async => reached = true),
      );

    var done = false;
    unawaited(lifecycle.cleanup().beforeLogout().then((_) => done = true));
    await tester.pump(const Duration(seconds: 19));
    expect(done, isFalse);
    await tester.pump(const Duration(seconds: 2));

    expect(done, isTrue);
    expect(reached, isTrue);
    expect(errors, [isA<TimeoutException>(), isA<StateError>()]);
  });
}

class _Answer extends ApiInterceptor {
  final Map<String, dynamic> body;

  _Answer(this.body);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) =>
      handler.resolve(
        Response(requestOptions: options, statusCode: 200, data: body),
      );
}
