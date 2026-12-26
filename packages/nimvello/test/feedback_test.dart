import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello/nimvello.dart' hide NotificationConfig;
import 'package:nimvello/testing.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

class _Presenter implements FeedbackPresenter {
  final successes = <String>[];
  final errors = <String>[];
  ConfirmationRequest? request;

  @override
  void success(String message) => successes.add(message);

  @override
  void error(String message) => errors.add(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async {
    this.request = request;
    return true;
  }
}

class _Controller extends NimvelloController {}

void main() {
  const config = NimvelloConfig(
    appName: 'Test',
    apiBaseUrl: 'https://example.test',
    notifications: NotificationConfig(enabled: false),
  );
  const request = ConfirmationRequest(
    title: 'Delete',
    message: 'Continue?',
    confirmLabel: 'Delete',
    cancelLabel: 'Cancel',
  );

  setUp(() {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(Get.reset);

  test('missing presenter ignores messages and rejects confirmation', () async {
    Nimvello.feedback.success('saved');
    Nimvello.feedback.error('failed');
    expect(() => Nimvello.feedback.confirm(request), throwsStateError);
    final controller = _Controller();
    expect(await controller.run(() async => 1, successMessage: 'saved'), 1);
    expect(
      await controller.run<int>(() async => throw StateError('failed')),
      isNull,
    );
    expect(controller.error.value, contains('failed'));
    expect(controller.loading.value, isFalse);
  });

  test('boot registers presenter and run reports results', () async {
    final presenter = _Presenter();
    await Nimvello.boot(config: config, feedback: presenter);
    expect(Nimvello.feedback, same(presenter));
    expect(request.destructive, isFalse);
    expect(await Nimvello.feedback.confirm(request), isTrue);
    expect(presenter.request, same(request));
    final controller = _Controller();
    expect(await controller.run(() async => 1, successMessage: 'saved'), 1);
    await controller.run<void>(
      () async => throw StateError('oops'),
      errorMessage: 'failed',
    );
    await controller.run<void>(
      () async => throw StateError('quiet'),
      reportError: false,
    );
    expect(presenter.successes, ['saved']);
    expect(presenter.errors, ['failed']);
    await expectLater(
      controller.run<void>(
        () async => throw StateError('again'),
        rethrowError: true,
      ),
      throwsStateError,
    );
    expect(controller.loading.value, isFalse);
    Get.reset();
    await Nimvello.boot(config: config);
    expect(() => Nimvello.feedback.confirm(request), throwsStateError);
  });

  test('FakeFeedback records what testBoot code shows', () async {
    final feedback = FakeFeedback();
    await Nimvello.testBoot(feedback: feedback);
    addTearDown(Nimvello.reset);

    final controller = _Controller();
    await controller.run(() async => 1, successMessage: 'saved');
    await controller.run<int>(() async => throw StateError('failed'));

    expect(feedback.successes, ['saved']);
    expect(feedback.errors.single, contains('failed'));
    expect(await Nimvello.feedback.confirm(request), isFalse);
    feedback.confirms = true;
    expect(await Nimvello.feedback.confirm(request), isTrue);
    expect(feedback.confirmations, [request, request]);
    expect(() => feedback.errors.add('x'), throwsUnsupportedError);
  });
}
