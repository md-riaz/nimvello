import 'package:dio/dio.dart' as dio;
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  const config = NimvelloConfig(
    appName: 'Phone',
    notifications: NotificationConfig(enabled: false),
  );

  test('an app without an API keeps its secret out of requests', () async {
    final storage = InMemoryStorage();
    await Nimvello.testBoot(
      config: config,
      storage: storage,
      authDriver: FakeAuthDriver(),
    );
    await Nimvello.login('me');
    String? sent;
    (Nimvello.api as NimvelloApiService).dio.interceptors.add(
      dio.InterceptorsWrapper(
        onRequest: (options, handler) {
          sent = options.headers['Authorization'] as String?;
          handler.reject(
            dio.DioException(
              requestOptions: options,
              response: dio.Response(requestOptions: options, statusCode: 401),
            ),
            true,
          );
        },
      ),
    );

    await expectLater(
      Nimvello.api.get<Object?>('https://other.test/things'),
      throwsA(
        isA<ApiException>().having((e) => e.sessionEnded, 'ended', isFalse),
      ),
    );

    expect(sent, isNull);
    expect(Nimvello.api.onUnauthorized, isNull);
    expect(Nimvello.auth.check, isTrue);
  });

  test('boot resumes a restored session without waiting for it', () async {
    final storage = InMemoryStorage();
    await Nimvello.testBoot(
      config: config,
      storage: storage,
      authDriver: FakeAuthDriver(),
    );
    await Nimvello.login('me');

    final driver = _NeverResumes();
    await Nimvello.testBoot(
      config: config,
      storage: storage,
      authDriver: driver,
    );

    expect(Nimvello.auth.check, isTrue);
    expect(driver.resumes, 1);

    driver.sink!.end(AuthEnd.rejected);
    await Nimvello.logout();
    expect(Nimvello.auth.check, isFalse);
    expect(driver.signOuts, [false]);
  });

  test('a reset leaves the last sink without effect', () async {
    final driver = FakeAuthDriver();
    await Nimvello.testBoot(config: config, authDriver: driver);
    await Nimvello.login('me');
    final auth = Nimvello.auth;

    await Nimvello.reset();
    driver.sink!.end(AuthEnd.rejected);
    await Future<void>.delayed(Duration.zero);

    expect(auth.endReason, isNull);
    expect(driver.signOuts, isEmpty);
  });
}

base class _NeverResumes extends FakeAuthDriver {
  @override
  Future<void> resume(AuthSession session, AuthSink sink) async {
    await super.resume(session, sink);
    await Future<void>.delayed(const Duration(days: 1));
  }
}
