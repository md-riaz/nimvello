import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';

import '../core/facade.dart';
import 'failure_message.dart';

/// The base controller: [run] wraps async work, [loading] and [failure] say
/// how it goes.
abstract class NimvelloController extends GetxController {
  /// `true` while any [run] is running.
  final RxBool loading = false.obs;

  final _failed = Rxn<({NimvelloFailure failure, String? message})>();
  int _running = 0;

  /// Why the last [run] that failed did so, or `null`. Reactive.
  ///
  /// Starting a [run] clears it. One that succeeds leaves it alone, so of the
  /// runs that overlap, none hides the failure of another. The [Result] of a
  /// run tells how that run went.
  NimvelloFailure? get failure => _failed.value?.failure;

  /// The text of [failure] for the user, or `null`: the `errorMessage` given to
  /// [run], else [NimvelloFailureMessage.message]. Reactive.
  String? get errorMessage => switch (_failed.value) {
    null => null,
    (:final failure, :final message) => message ?? failure.message,
  };

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Runs [task] and returns what it came to. Never throws what [task] throws:
  /// that is the [Failed.failure], whose `cause` is kept for logs.
  ///
  /// On failure it sets [failure] and reports [errorMessage], or else the
  /// translated text of the failure, through `Nimvello.feedback`. Set
  /// [reportError] to `false` to show it yourself. A request whose session ended
  /// is never reported, and a sign-in that the user gave up is not a [failure].
  ///
  /// ```dart
  /// if (await run(() => repository.destroy(id)) case Failed()) return;
  /// items.removeWhere((item) => item.id == id);
  /// ```
  Future<Result<T>> run<T>(
    Future<T> Function() task, {
    String? successMessage,
    String? errorMessage,
    bool reportError = true,
  }) async {
    clearFailure();
    _running++;
    loading.value = true;
    try {
      final value = await task();
      if (successMessage != null) Nimvello.feedback.success(successMessage);
      return Success(value);
    } catch (exception, stackTrace) {
      final failure = NimvelloFailure.from(exception, stackTrace);
      // The user gave up on the sign-in: there is nothing to tell them.
      if (exception is! AuthCancelledException) {
        _failed.value = (failure: failure, message: errorMessage);
        // The text on screen says nothing about a bug, so the log has to.
        if (kDebugMode && failure is UnexpectedFailure) {
          debugPrint('$runtimeType.run failed: $exception\n$stackTrace');
        }
        // The app is leaving for the login page, which says why.
        final sessionEnded =
            exception is AuthSessionEndedException ||
            exception is ApiException && exception.sessionEnded;
        if (reportError && !sessionEnded) {
          Nimvello.feedback.error(errorMessage ?? failure.message);
        }
      }
      return Failed(failure);
    } finally {
      if (--_running == 0) loading.value = false;
    }
  }

  void clearFailure() => _failed.value = null;

  /// Subscribes to [source], routing each event to [onData], and cancels the
  /// subscription automatically when this controller is disposed ([onClose]).
  ///
  /// Use this to bind a reactive source — e.g. a `nimvello_db` `watchAll()` /
  /// `watchQuery(...)` stream — into controller state without hand-managing a
  /// [StreamSubscription]:
  ///
  /// ```dart
  /// final messages = <Message>[].obs;
  ///
  /// @override
  /// void onInit() {
  ///   super.onInit();
  ///   listenStream(repo.watchAll(), messages.assignAll);
  /// }
  /// ```
  ///
  /// Returns the [StreamSubscription] so a caller can cancel it early if it
  /// needs to; that is optional — [onClose] cancels any still-active ones.
  StreamSubscription<T> listenStream<T>(
    Stream<T> source,
    void Function(T event) onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final subscription = source.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
    _subscriptions.add(subscription);
    return subscription;
  }

  @override
  void onClose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    super.onClose();
  }
}
