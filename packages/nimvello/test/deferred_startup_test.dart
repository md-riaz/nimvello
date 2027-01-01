import 'dart:async';

import 'package:dio/dio.dart' as dio;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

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
    final plugin = _Plugin(after: Completer<void>().future);
    var taskRan = false;

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [plugin],
      interceptors: [_NeverAnswers()],
      afterFirstFrame: [() async => taskRan = true],
    );

    expect(Nimvello.auth.check, isTrue);
    expect(plugin.registered, isTrue);
    expect(plugin.afterCalls, 0);
    expect(taskRan, isFalse);

    var ready = false;
    unawaited(Nimvello.ready.then((_) => ready = true));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(plugin.afterCalls, 1);
    expect(taskRan, isTrue);
    expect(ready, isFalse, reason: 'the plugin is still starting');
  });

  testWidgets('a failed deferred step is reported and stops nothing else', (
    tester,
  ) async {
    final observer = _Observer();
    var taskRan = false;

    await Nimvello.boot(
      config: config,
      storage: FakeStorage(),
      plugins: [_Plugin(error: StateError('broken'))],
      timer: BootTimer(observer: observer),
      afterFirstFrame: [
        () async => throw ArgumentError('broken too'),
        () async => taskRan = true,
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await Nimvello.ready;

    expect(taskRan, isTrue);
    expect(tester.takeException(), isNull);
    expect([
      for (final m in observer.measurements)
        if (m.outcome != BootOutcome.success) (m.parent, m.component),
    ], containsAll([('plugin', 'after_first_frame'), (null, 'app_task')]));
    expect(Nimvello.bootReport!.outcome, BootOutcome.success);
  });

  testWidgets('reset during the start is safe', (tester) async {
    final after = Completer<void>();

    await Nimvello.boot(
      config: config,
      storage: await signedInStorage(),
      plugins: [_Plugin(after: after.future)],
      interceptors: [_Answers()],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final ready = Nimvello.ready;

    await Nimvello.reset();
    await ready;
    after.completeError(StateError('late'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('reset before the first frame cancels the start', (tester) async {
    var ran = false;
    await Nimvello.boot(
      config: config,
      storage: FakeStorage(),
      afterFirstFrame: [() async => ran = true],
    );
    await Nimvello.reset();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(ran, isFalse);
  });

  test('testBoot runs the deferred steps before it returns', () async {
    final plugin = _Plugin();
    await Nimvello.testBoot(plugins: [plugin]);

    expect(plugin.afterCalls, 1);
    await Nimvello.ready;
  });

  test('ready completes before boot', () => Nimvello.ready);

  test('boot passes the HTTP timeouts and trusted origins on', () async {
    await Nimvello.testBoot(
      config: NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://api.test',
        connectTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 4),
        sendTimeout: null,
        trustedOrigins: [Uri.parse('https://files.test')],
      ),
    );

    final options = (Nimvello.api as NimvelloApiService).dio.options;
    expect(options.connectTimeout, const Duration(seconds: 3));
    expect(options.receiveTimeout, const Duration(seconds: 4));
    expect(options.sendTimeout, isNull);
    expect((Nimvello.api as NimvelloApiService).trustedOrigins, {
      Uri.parse('https://files.test'),
    });
  });
}

class _Plugin extends NimvelloPlugin {
  _Plugin({this.after, this.error});

  final Future<void>? after;
  final Object? error;
  bool registered = false;
  int afterCalls = 0;

  @override
  String get name => 'plugin';

  @override
  Future<void> register(NimvelloContext context) async => registered = true;

  @override
  Future<void> afterFirstFrame(NimvelloContext context) async {
    afterCalls++;
    if (error case final error?) throw error;
    await after;
  }
}

class _Observer extends BootObserver {
  final measurements = <BootMeasurement>[];

  @override
  void onMeasurement(BootMeasurement measurement) =>
      measurements.add(measurement);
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
