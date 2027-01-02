import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'store_updates.dart';

/// Official-store updates. `NimvelloAppUpdates.updates` returns it.
///
/// An operation that fails throws an [AppUpdateException]. Outcomes that are
/// expected, such as a cancelled download or a busy app, are an
/// [UpdateAction].
abstract interface class AppUpdates {
  /// Whether the host asks not to be interrupted now.
  bool get isDeferred;

  /// The store listing, in the order [openStore] tries them.
  List<Uri> get storeLinks;

  /// The current download or install state. It stays [UpdatePhase.idle] where
  /// downloading and installing are not separate steps.
  ValueListenable<UpdateState> get state;

  /// Emits when [state] becomes [UpdatePhase.downloaded]. A late listener should
  /// read [state] or call [check] instead.
  Stream<void> get downloadReady;

  /// Asks the store. Concurrent checks share one request.
  Future<UpdateCheck> check();

  /// Runs the platform's default flow. Call from the foreground.
  Future<UpdateAction> update(UpdateCheck offer);

  /// Downloads an available update without installing it. Call from the
  /// foreground. [UpdateAction.downloadStarted] means the Store accepted the
  /// request; [state] reports progress and completion.
  Future<UpdateAction> download(UpdateCheck offer);

  /// Installs a downloaded update, which can close or restart the app. Accepts
  /// the offer that was downloaded, or one with [UpdateStatus.readyToInstall].
  Future<UpdateAction> install(UpdateCheck offer);

  /// Opens the store listing.
  Future<UpdateAction> openStore();
}

/// The operation of [AppUpdates] that failed.
enum UpdateOperation { check, update, download, install, openStore }

/// The store, or the platform around it, could not do what was asked.
final class AppUpdateException implements FailureSource {
  const AppUpdateException(this.operation, this.cause);

  final UpdateOperation operation;

  /// What was thrown, for logs.
  final Object cause;

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      cause is TimeoutException
      ? TimeoutFailure(this, stackTrace)
      : UnexpectedFailure(this, stackTrace);

  @override
  String toString() => 'Store ${operation.name} failed: $cause';
}
