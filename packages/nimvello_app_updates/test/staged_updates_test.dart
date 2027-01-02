import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_app_updates/nimvello_app_updates.dart';

const _channel = MethodChannel('dev.nimvello/app_updates');
const _play = MethodChannel('in_app_update_flutter');
const _playEvents = EventChannel('in_app_update_flutter/installStateAndroid');

const _offer = (
  status: UpdateStatus.available,
  version: null,
  canUpdateInApp: true,
);

Matcher _failure(UpdateOperation operation) => isA<AppUpdateException>().having(
  (error) => error.operation,
  'operation',
  operation,
);

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

UpdatePhase _phase(StoreAppUpdates updates) => updates.state.value.phase;

class _Marker implements UpdateMarkerStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? marker) async => value = marker;
}

/// Stands in for the Windows plugin.
class _Store {
  _Store() {
    _messenger.setMockMethodCallHandler(_channel, (call) {
      calls.add(call.method);
      if (call.method == 'check') {
        return Future.value({
          'status': status,
          'canUpdateInApp': status == 'available',
          'package': package,
        });
      }
      reply = Completer<Object?>();
      return reply!.future;
    });
    addTearDown(() => _messenger.setMockMethodCallHandler(_channel, null));
  }

  String status = 'available';
  String package = 'app_1.0.0.0';
  final calls = <String>[];
  Completer<Object?>? reply;

  Future<void> progress(
    String operation,
    double progress, {
    bool deploying = false,
  }) async {
    await _messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(
        MethodCall('state', {
          'operation': operation,
          'progress': progress,
          'deploying': deploying,
        }),
      ),
      (_) {},
    );
    await pumpEventQueue();
  }

  Future<void> finish(String outcome) async {
    reply!.complete({'outcome': outcome, 'package': package});
    await pumpEventQueue();
  }
}

StoreAppUpdates _windows({
  UpdateMarkerStore? marker,
  bool Function()? shouldDefer,
}) {
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  final updates = StoreAppUpdates.official(
    markerStore: marker,
    shouldDefer: shouldDefer,
  );
  addTearDown(() {
    updates.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
  return updates;
}

/// Only check and update, as an adapter written before staged updates.
class _PlainAdapter implements StoreUpdateAdapter {
  @override
  Future<UpdateCheck> check() async => _offer;

  @override
  Future<UpdateAction> update(UpdateCheck offer) async =>
      UpdateAction.installationRequested;
}

class _StagedAdapter extends _PlainAdapter implements StagedUpdateAdapter {
  final events = StreamController<UpdateState>.broadcast();
  final pending = Completer<UpdateAction>();
  int downloads = 0;
  Completer<UpdateStatus>? checking;
  UpdateStatus status = UpdateStatus.available;

  @override
  Future<UpdateCheck> check() async => (
    status: checking == null ? status : await checking!.future,
    version: null,
    canUpdateInApp: true,
  );

  @override
  Stream<UpdateState> get states => events.stream;

  @override
  Future<UpdateAction> download(UpdateCheck offer) {
    downloads++;
    return pending.future;
  }

  @override
  Future<UpdateAction> install(UpdateCheck offer) async =>
      throw StateError('Install refused');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reports Windows progress, then ready to install', () async {
    final store = _Store();
    final updates = _windows();
    final offer = await updates.check();
    var ready = 0;
    updates.downloadReady.listen((_) => ready++);

    UpdateAction? action;
    unawaited(updates.download(offer).then((value) => action = value));
    await pumpEventQueue();
    expect(_phase(updates), UpdatePhase.pending);
    expect(action, isNull);

    await store.progress('download', 0);
    expect(action, isNull);
    await store.progress('download', 0.4);
    expect(action, UpdateAction.downloadStarted);
    expect(
      updates.state.value,
      const UpdateState(UpdatePhase.downloading, progress: 0.4),
    );

    expect(await updates.download(offer), UpdateAction.deferred);
    expect(await updates.update(offer), UpdateAction.deferred);
    expect(await updates.install(offer), UpdateAction.deferred);
    expect(store.calls, ['check', 'download']);

    await store.finish('downloaded');
    expect(
      updates.state.value,
      const UpdateState(UpdatePhase.downloaded, progress: 1),
    );
    expect(ready, 1);
    // Download alone never asks the Store to install.
    expect(store.calls, ['check', 'download']);
  });

  test('installs a downloaded update and reports its progress', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    await store.finish('downloaded');
    expect(await download, UpdateAction.downloadStarted);

    final install = updates.install(_offer);
    await pumpEventQueue();
    expect(_phase(updates), UpdatePhase.installing);
    await store.progress('install', 0.4);
    expect(updates.state.value.progress, 0.5);
    await store.progress('install', 0.9);
    expect(_phase(updates), UpdatePhase.installing);
    await store.finish('installationRequested');
    expect(await install, UpdateAction.installationRequested);
    expect(store.calls, ['download', 'install']);
  });

  for (final (outcome, action, phase) in [
    ('cancelled', UpdateAction.cancelled, UpdatePhase.cancelled),
    ('unsupported', UpdateAction.unsupported, UpdatePhase.idle),
    ('upToDate', UpdateAction.unsupported, UpdatePhase.idle),
  ]) {
    test('a Windows download ending in $outcome', () async {
      final store = _Store();
      final marker = _Marker();
      final updates = _windows(marker: marker);
      final download = updates.download(_offer);
      await pumpEventQueue();
      await store.finish(outcome);
      expect(await download, action);
      expect(_phase(updates), phase);
      expect(marker.value, isNull);
    });
  }

  test('a refused Windows download throws and stays failed', () async {
    final store = _Store();
    final marker = _Marker();
    final updates = _windows(marker: marker);
    final download = expectLater(
      updates.download(_offer),
      throwsA(_failure(UpdateOperation.download)),
    );
    await pumpEventQueue();
    await store.finish('other');
    await download;
    expect(_phase(updates), UpdatePhase.failed);
    expect(marker.value, isNull);
  });

  test('a failed installation throws and keeps the download', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    await store.finish('downloaded');
    await download;
    final install = expectLater(
      updates.install(_offer),
      throwsA(_failure(UpdateOperation.install)),
    );
    await pumpEventQueue();
    await store.finish('other');
    await install;
    expect(_phase(updates), UpdatePhase.downloaded);
  });

  test('reports a failure after the download started', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    await store.progress('download', 0.2);
    expect(await download, UpdateAction.downloadStarted);
    store.reply!.completeError(PlatformException(code: 'store_update_failed'));
    await pumpEventQueue();
    expect(_phase(updates), UpdatePhase.failed);
  });

  test('a busy native Store is a deferral', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    store.reply!.completeError(PlatformException(code: 'store_busy'));
    expect(await download, UpdateAction.deferred);
    expect(_phase(updates), UpdatePhase.idle);
    final update = updates.update(_offer);
    await pumpEventQueue();
    store.reply!.completeError(PlatformException(code: 'store_busy'));
    expect(await update, UpdateAction.deferred);
  });

  test('a cancelled installation keeps the download', () async {
    final store = _Store();
    final updates = _windows();
    var ready = 0;
    updates.downloadReady.listen((_) => ready++);
    final download = updates.download(_offer);
    await pumpEventQueue();
    await store.finish('downloaded');
    await download;
    final install = updates.install(_offer);
    await pumpEventQueue();
    await store.finish('cancelled');
    expect(await install, UpdateAction.cancelled);
    expect(_phase(updates), UpdatePhase.downloaded);
    expect(ready, 1);
  });

  test('remembers a download until the installed package changes', () async {
    final store = _Store();
    final marker = _Marker();
    final first = _windows(marker: marker);
    final download = first.download(_offer);
    await pumpEventQueue();
    await store.finish('downloaded');
    await download;
    expect(marker.value, 'app_1.0.0.0');

    final restarted = _windows(marker: marker);
    final offer = await restarted.check();
    expect(offer.status, UpdateStatus.readyToInstall);
    expect(offer.canUpdateInApp, isTrue);
    expect(_phase(restarted), UpdatePhase.downloaded);

    store.package = 'app_1.1.0.0';
    expect(
      (await _windows(marker: marker).check()).status,
      UpdateStatus.available,
    );
    expect(marker.value, isNull);
  });

  test('forgets the marker when there is no update left', () async {
    final store = _Store()..status = 'upToDate';
    final marker = _Marker()..value = 'app_1.0.0.0';
    expect(
      (await _windows(marker: marker).check()).status,
      UpdateStatus.upToDate,
    );
    expect(marker.value, isNull);
    expect(store.calls, ['check']);
  });

  test('keeps the download for this instance without a marker store', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    await store.finish('downloaded');
    await download;
    expect((await updates.check()).status, UpdateStatus.readyToInstall);
  });

  test('deferral blocks download and install', () async {
    final store = _Store();
    final updates = _windows(shouldDefer: () => true);
    expect(await updates.download(_offer), UpdateAction.deferred);
    expect(await updates.install(_offer), UpdateAction.deferred);
    expect(store.calls, isEmpty);
    expect(_phase(updates), UpdatePhase.idle);
  });

  test('install needs a download first', () async {
    final store = _Store();
    final updates = _windows();
    expect(await updates.install(_offer), UpdateAction.unsupported);
    expect(store.calls, isEmpty);
  });

  test('maps Play install states to progress', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final calls = <String>[];
    MockStreamHandlerEventSink? sink;
    var result = 0;
    _messenger.setMockMethodCallHandler(_play, (call) async {
      calls.add(call.method);
      return call.method == 'startFlexibleUpdateAndroid' ? result : null;
    });
    _messenger.setMockStreamHandler(
      _playEvents,
      MockStreamHandler.inline(onListen: (_, events) => sink = events),
    );
    final updates = StoreAppUpdates.official();
    addTearDown(() {
      updates.dispose();
      _messenger.setMockMethodCallHandler(_play, null);
      _messenger.setMockStreamHandler(_playEvents, null);
      debugDefaultTargetPlatformOverride = null;
    });
    var ready = 0;
    updates.downloadReady.listen((_) => ready++);
    await pumpEventQueue();

    Future<void> event(int status, [int done = 0, int total = 0]) async {
      sink!.success({
        'status': status,
        'bytesDownloaded': done,
        'totalBytesToDownload': total,
      });
      await pumpEventQueue();
    }

    expect(await updates.download(_offer), UpdateAction.downloadStarted);
    expect(_phase(updates), UpdatePhase.pending);
    await event(2, 25, 100);
    expect(
      updates.state.value,
      const UpdateState(UpdatePhase.downloading, progress: 0.25),
    );
    expect(await updates.download(_offer), UpdateAction.deferred);
    await event(2);
    expect(updates.state.value.progress, isNull);
    await event(6);
    expect(_phase(updates), UpdatePhase.cancelled);
    await event(5);
    expect(_phase(updates), UpdatePhase.failed);

    result = 1;
    expect(await updates.download(_offer), UpdateAction.cancelled);
    expect(_phase(updates), UpdatePhase.cancelled);

    await event(11);
    await event(11);
    expect(_phase(updates), UpdatePhase.downloaded);
    expect(ready, 1);
    expect(await updates.install(_offer), UpdateAction.installationRequested);
    expect(calls.last, 'completeUpdateAndroid');
  });

  test('an adapter with only check and update still works', () async {
    final updates = StoreAppUpdates(adapter: _PlainAdapter());
    addTearDown(updates.dispose);
    final offer = await updates.check();
    expect(await updates.update(offer), UpdateAction.installationRequested);
    expect(await updates.download(offer), UpdateAction.unsupported);
    expect(await updates.install(offer), UpdateAction.unsupported);
    expect(_phase(updates), UpdatePhase.idle);
    expect(await updates.downloadReady.isEmpty, isTrue);
  });

  /// An adapter whose download was seen to start, with nothing heard after.
  Future<(StoreAppUpdates, _StagedAdapter)> downloading() async {
    final adapter = _StagedAdapter()..status = UpdateStatus.downloading;
    final updates = StoreAppUpdates(adapter: adapter);
    addTearDown(updates.dispose);
    await updates.check();
    expect(_phase(updates), UpdatePhase.downloading);
    return (updates, adapter);
  }

  test('a check finds a download that finished unheard', () async {
    final (updates, adapter) = await downloading();
    var ready = 0;
    updates.downloadReady.listen((_) => ready++);
    adapter.status = UpdateStatus.readyToInstall;

    await updates.check();
    await pumpEventQueue();

    expect(_phase(updates), UpdatePhase.downloaded);
    expect(ready, 1);
  });

  test('a check finds a download that failed unheard', () async {
    final (updates, adapter) = await downloading();
    adapter.status = UpdateStatus.available;

    await updates.check();

    expect(_phase(updates), UpdatePhase.idle);
  });

  test('a check does not end a request in flight', () async {
    final adapter = _StagedAdapter();
    final updates = StoreAppUpdates(adapter: adapter);
    addTearDown(updates.dispose);
    final download = updates.download(_offer);

    for (final status in [
      UpdateStatus.available,
      UpdateStatus.readyToInstall,
    ]) {
      adapter.status = status;
      await updates.check();
      expect(_phase(updates), UpdatePhase.pending);
    }
    adapter.pending.complete(UpdateAction.downloadStarted);
    await download;
  });

  test('a check older than the latest state does not replace it', () async {
    final adapter = _StagedAdapter()..checking = Completer<UpdateStatus>();
    final updates = StoreAppUpdates(adapter: adapter);
    addTearDown(updates.dispose);
    final check = updates.check();
    adapter.pending.complete(UpdateAction.downloadStarted);
    await updates.download(_offer);
    adapter.checking!.complete(UpdateStatus.available);

    await check;

    expect(_phase(updates), UpdatePhase.pending);
  });

  test('a check during a Windows download does not end it', () async {
    final store = _Store();
    final updates = _windows();
    final download = updates.download(_offer);
    await pumpEventQueue();
    final reply = store.reply!;
    await store.progress('download', 0.4);
    expect(await download, UpdateAction.downloadStarted);

    // The Store still lists the update as available.
    await updates.check();
    expect(_phase(updates), UpdatePhase.downloading);

    reply.complete({'outcome': 'downloaded', 'package': store.package});
    await pumpEventQueue();
    expect(_phase(updates), UpdatePhase.downloaded);
  });

  test('a second call does not reach a custom adapter', () async {
    final adapter = _StagedAdapter();
    final updates = StoreAppUpdates(adapter: adapter);
    addTearDown(updates.dispose);
    final first = updates.download(_offer);
    expect(await updates.download(_offer), UpdateAction.deferred);
    final refused = expectLater(
      first,
      throwsA(_failure(UpdateOperation.download)),
    );
    adapter.pending.completeError(StateError('Download refused'));
    await refused;
    expect(_phase(updates), UpdatePhase.failed);
    expect(adapter.downloads, 1);
  });
}
