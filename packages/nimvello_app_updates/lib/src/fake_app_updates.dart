import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_updates.dart';
import 'store_updates.dart';

/// An [AppUpdates] that asks no store.
///
/// ```dart
/// final updates = FakeAppUpdates()..offer = FakeAppUpdates.available;
/// await Nimvello.testBoot(
///   plugins: [NimvelloAppUpdatesPlugin(updates: updates)],
/// );
/// ```
class FakeAppUpdates implements AppUpdates {
  FakeAppUpdates({this.storeLinks = const []});

  /// An update that can be installed in the app.
  static const UpdateCheck available = (
    status: UpdateStatus.available,
    version: '2',
    canUpdateInApp: true,
  );

  /// What [check] answers.
  UpdateCheck offer = (
    status: UpdateStatus.upToDate,
    version: null,
    canUpdateInApp: false,
  );

  /// What [update], [download], [install] and [openStore] answer. While `null`
  /// each answers that it started what was asked.
  UpdateAction? action;

  /// While set, every operation throws an [AppUpdateException] with this as
  /// its cause.
  Object? failure;

  @override
  bool isDeferred = false;

  @override
  final List<Uri> storeLinks;

  /// The operations that were asked for, in order.
  final calls = <UpdateOperation>[];

  final _state = ValueNotifier(const UpdateState(UpdatePhase.idle));
  final _ready = StreamController<void>.broadcast(sync: true);

  @override
  ValueListenable<UpdateState> get state => _state;

  @override
  Stream<void> get downloadReady => _ready.stream;

  /// Moves [state] to [next], as a store would.
  void emit(UpdateState next) {
    final wasDownloaded = _state.value.phase == UpdatePhase.downloaded;
    _state.value = next;
    if (!wasDownloaded && next.phase == UpdatePhase.downloaded) {
      _ready.add(null);
    }
  }

  @override
  Future<UpdateCheck> check() async {
    _record(UpdateOperation.check);
    return offer;
  }

  @override
  Future<UpdateAction> update(UpdateCheck offer) =>
      _act(UpdateOperation.update, UpdateAction.installationRequested);

  @override
  Future<UpdateAction> download(UpdateCheck offer) =>
      _act(UpdateOperation.download, UpdateAction.downloadStarted);

  @override
  Future<UpdateAction> install(UpdateCheck offer) =>
      _act(UpdateOperation.install, UpdateAction.installationRequested);

  @override
  Future<UpdateAction> openStore() =>
      _act(UpdateOperation.openStore, UpdateAction.storeOpened);

  Future<UpdateAction> _act(
    UpdateOperation operation,
    UpdateAction done,
  ) async {
    if (isDeferred) return UpdateAction.deferred;
    _record(operation);
    return action ?? done;
  }

  void _record(UpdateOperation operation) {
    calls.add(operation);
    if (failure case final cause?) {
      throw AppUpdateException(operation, cause);
    }
  }
}
