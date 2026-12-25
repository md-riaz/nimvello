import 'dart:async';

import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';

import '../core/facade.dart';

abstract class NimvelloController extends GetxController {
  final RxBool loading = false.obs;
  final RxString error = ''.obs;

  String? get errorMessage => error.value.isEmpty ? null : error.value;

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Runs [task] with loading/error bookkeeping.
  ///
  /// On failure the exception message is stored in [error] and, by default, a
  /// error is reported. Presentation is opt-out so a controller can orchestrate
  /// async work without forcing UI:
  ///
  /// - [reportError] (default `true`) — set `false` to handle the error via
  ///   the reactive [error] field instead (e.g. inline field errors). A
  ///   request whose session ended is never reported.
  /// - [rethrowError] (default `false`) — set `true` to rethrow after recording
  ///   the error, so callers can branch on failure rather than a `null` result.
  Future<T?> run<T>(
    Future<T> Function() task, {
    String? successMessage,
    String? errorMessage,
    bool reportError = true,
    bool rethrowError = false,
  }) async {
    clearError();
    try {
      loading.value = true;
      final result = await task();
      if (successMessage != null) Nimvello.feedback.success(successMessage);
      return result;
    } catch (exception) {
      final message =
          errorMessage ??
          (Nimvello.isBooted
              ? Nimvello.config.errorFormatter?.call(exception)
              : null) ??
          exception.toString();
      error.value = message;
      // The app is leaving for the login page, which says why, or the user
      // gave up on the sign-in.
      final quiet =
          exception is AuthCancelledException ||
          exception is AuthSessionEndedException ||
          exception is ApiException && exception.sessionEnded;
      if (reportError && !quiet) Nimvello.feedback.error(message);
      if (rethrowError) rethrow;
      return null;
    } finally {
      loading.value = false;
    }
  }

  void clearError() => error.value = '';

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
