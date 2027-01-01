import 'dart:async';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

/// Minimal concrete [NimvelloController] used only to exercise [listenStream]
/// / [onClose]. Its `run` and `listenStream` are the
/// base ones.
class _TestController extends NimvelloController {}

void main() {
  setUp(() {
    Get.testMode = true;
  });

  tearDown(() {
    Get.reset();
  });

  test(
    'listenStream delivers events to onData and auto-cancels on onClose',
    () async {
      final controller = _TestController();
      final source = StreamController<int>.broadcast();
      final received = <int>[];

      final subscription = controller.listenStream(source.stream, received.add);

      // listenStream hands back a usable StreamSubscription.
      expect(subscription, isA<StreamSubscription<int>>());

      source.add(1);
      await pumpEventQueue();
      expect(received, [1]);

      source.add(2);
      await pumpEventQueue();
      expect(received, [1, 2]);

      // Disposing the controller cancels the subscription automatically —
      // no more events should be delivered after this point.
      controller.onClose();

      source.add(3);
      await pumpEventQueue();
      expect(received, [1, 2]);

      await source.close();
    },
  );

  test(
    'listenStream subscription can be cancelled early without error',
    () async {
      final controller = _TestController();
      final source = StreamController<int>.broadcast();
      final received = <int>[];

      final subscription = controller.listenStream(source.stream, received.add);

      // Early cancel — should be a no-op safe call, and onClose's later
      // cancel-again must not throw.
      await subscription.cancel();

      source.add(1);
      await pumpEventQueue();
      expect(received, isEmpty);

      // Double-cancel via onClose must not throw.
      expect(controller.onClose, returnsNormally);

      await source.close();
    },
  );

  group('run()', () {
    late FakeFeedback feedback;
    late _TestController controller;

    setUp(() async {
      feedback = FakeFeedback();
      await Nimvello.testBoot(feedback: feedback);
      controller = _TestController();
    });
    tearDown(Nimvello.reset);

    test('returns the value of the task', () async {
      final result = await controller.run(() async => 7);

      expect((result as Success<int>).value, 7);
      expect(controller.failure, isNull);
      expect(controller.errorMessage, isNull);
    });

    test('returns the failure and never shows what was thrown', () async {
      final thrown = StateError('DioException [secret]');
      final result = await controller.run<int>(() async => throw thrown);

      final failure = (result as Failed<int>).failure;
      expect(failure, isA<UnexpectedFailure>());
      expect(failure.cause, same(thrown));
      expect(failure.stackTrace, isNotNull);
      expect(controller.failure, same(failure));
      expect(controller.errorMessage, 'Something went wrong.');
      expect(feedback.errors, ['Something went wrong.']);
    });

    test('derives the text from the kind of failure', () async {
      const texts = {
        ApiException(message: 'raw', isConnectionError: true):
            'Could not reach the server. Check your connection.',
        ApiException(message: 'raw', isTimeout: true):
            'The server took too long to answer.',
        ApiException(message: 'raw', statusCode: 401):
            'Your sign-in was not accepted. Sign in again.',
        ApiException(message: 'raw', statusCode: 403):
            'You are not allowed to do that.',
        ApiException(message: 'raw', statusCode: 404):
            'That could not be found.',
        ApiException(message: 'raw', statusCode: 422):
            'Please check the information you entered.',
        ApiException(message: 'raw', statusCode: 500):
            'The server could not handle the request. Try again later.',
        SecureStorageException(SecureStorageOperation.read, 'raw'):
            'The storage of this device could not be used.',
      };
      for (final MapEntry(key: thrown, value: text) in texts.entries) {
        await controller.run<void>(
          () async => throw thrown,
          reportError: false,
        );
        expect(controller.errorMessage, text);
      }
    });

    test('translates the text, also after the failure', () async {
      await controller.run<void>(() async => throw TimeoutException('slow'));

      Get.addTranslations({
        'bn': {'failure.timeout': 'দেরি'},
      });
      Get.locale = const Locale('bn');
      addTearDown(() => Get.locale = null);

      expect(controller.errorMessage, 'দেরি');
    });

    test(
      'NimvelloConfig.errorFormatter replaces the texts it wants to',
      () async {
        await Nimvello.testBoot(
          feedback: feedback,
          config: NimvelloConfig(
            appName: 'Test',
            apiBaseUrl: 'http://localhost',
            notifications: const NotificationConfig(enabled: false),
            errorFormatter: (failure) =>
                failure is TimeoutFailure ? 'Slow today.' : null,
          ),
        );

        await controller.run<void>(() async => throw TimeoutException('x'));
        expect(controller.errorMessage, 'Slow today.');
        await controller.run<void>(() async => throw StateError('x'));
        expect(controller.errorMessage, 'Something went wrong.');
      },
    );

    test('errorMessage replaces the text of one run', () async {
      await controller.run<void>(
        () async => throw Exception('raw'),
        errorMessage: 'Message could not be sent.',
      );

      expect(controller.errorMessage, 'Message could not be sent.');
      expect(feedback.errors, ['Message could not be sent.']);
    });

    test('a sign-in the user gave up is no failure of the screen', () async {
      final result = await controller.run<void>(
        () async => throw const AuthCancelledException(),
      );

      expect(result, isA<Failed<void>>());
      expect(controller.failure, isNull);
      expect(feedback.errors, isEmpty);
    });

    test('a new run clears the failure of one that ended', () async {
      await controller.run<void>(() async => throw StateError('x'));
      final next = Completer<void>();
      final running = controller.run(() => next.future);

      expect(controller.failure, isNull);
      next.complete();
      await running;
    });

    test('a run that succeeds keeps the failure of one beside it', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      final failing = controller.run(() => first.future);
      final succeeding = controller.run(() => second.future);

      first.completeError(TimeoutException('first'));
      expect(await failing, isA<Failed<void>>());
      expect(controller.loading.value, isTrue);

      second.complete();
      expect(await succeeding, isA<Success<void>>());
      expect(controller.failure, isA<TimeoutFailure>());
      expect(controller.loading.value, isFalse);
    });

    test('loading lasts until the last of the runs ends', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      final one = controller.run(() => first.future);
      final two = controller.run(() => second.future);

      second.complete();
      await two;
      expect(controller.loading.value, isTrue);

      first.completeError(StateError('x'));
      await one;
      expect(controller.loading.value, isFalse);
    });
  });
}
