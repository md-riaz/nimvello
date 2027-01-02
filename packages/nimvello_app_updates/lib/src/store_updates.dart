import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update_flutter/in_app_update_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_updates.dart';

enum UpdateStatus {
  available,
  downloading,
  readyToInstall,
  upToDate,
  unsupported,
}

enum UpdateAction {
  downloadStarted,
  installationRequested,
  storeOpened,
  cancelled,
  deferred,
  unsupported,
}

typedef UpdateCheck = ({
  UpdateStatus status,
  String? version,
  bool canUpdateInApp,
});

/// A store behind [StoreAppUpdates]. A method that fails throws.
abstract interface class StoreUpdateAdapter {
  Future<UpdateCheck> check();
  Future<UpdateAction> update(UpdateCheck offer);
}

/// Where an update is between being offered and being installed.
enum UpdatePhase {
  idle,
  pending,
  downloading,
  downloaded,
  installing,
  cancelled,
  failed,
}

@immutable
class UpdateState {
  const UpdateState(this.phase, {this.progress});

  final UpdatePhase phase;

  /// Download progress from 0 to 1, or null when it is not known.
  final double? progress;

  @override
  bool operator ==(Object other) =>
      other is UpdateState &&
      other.phase == phase &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(phase, progress);

  @override
  String toString() => 'UpdateState($phase, progress: $progress)';
}

/// Implemented by adapters that can download and install separately.
abstract interface class StagedUpdateAdapter implements StoreUpdateAdapter {
  /// Changes of an update that is being downloaded or installed.
  Stream<UpdateState> get states;

  /// Downloads without installing, so the app is never restarted.
  Future<UpdateAction> download(UpdateCheck offer);

  /// Installs a downloaded update. This can close the app.
  Future<UpdateAction> install(UpdateCheck offer);
}

/// An adapter whose store request can outlast the call that started it, and
/// whose checks do not report it.
abstract interface class _RequestTracking {
  bool get isRequestRunning;
}

/// Host storage for the Windows "already downloaded" marker.
///
/// The Microsoft Store does not say whether an offered update is already on the
/// device, so the installed package full name is saved after a download. Without
/// a store the marker lasts only as long as the [StoreAppUpdates] instance.
abstract interface class UpdateMarkerStore {
  Future<String?> read();

  /// Saves [marker], or removes the saved value when it is null.
  Future<void> write(String? marker);
}

/// The [AppUpdates] of the official stores. The host owns scheduling and
/// interruption policy.
///
/// [NimvelloAppUpdatesPlugin] registers one. Construct it yourself only where
/// there is no booted app, such as a background isolate.
class StoreAppUpdates implements AppUpdates {
  StoreAppUpdates({
    required this.adapter,
    this.storeLinks = const [],
    this.shouldDefer,
  });

  factory StoreAppUpdates.official({
    String? androidPackageName,
    String? microsoftProductId,
    bool Function()? shouldDefer,
    UpdateMarkerStore? markerStore,
  }) {
    final (adapter, links) = switch (kIsWeb ? null : defaultTargetPlatform) {
      TargetPlatform.android => (
        _OfficialStoreAdapter(android: true),
        [
          if (androidPackageName != null) ...[
            Uri(
              scheme: 'market',
              host: 'details',
              queryParameters: {'id': androidPackageName},
            ),
            Uri.https('play.google.com', '/store/apps/details', {
              'id': androidPackageName,
            }),
          ],
        ],
      ),
      TargetPlatform.windows => (
        _OfficialStoreAdapter(android: false, markerStore: markerStore),
        [
          if (microsoftProductId != null) ...[
            Uri(
              scheme: 'ms-windows-store',
              host: 'pdp',
              path: '/',
              queryParameters: {'productid': microsoftProductId},
            ),
            Uri.https('apps.microsoft.com', '/detail/$microsoftProductId'),
          ],
        ],
      ),
      _ => (null, <Uri>[]),
    };
    return StoreAppUpdates(
      adapter: adapter,
      storeLinks: links,
      shouldDefer: shouldDefer,
    );
  }

  final StoreUpdateAdapter? adapter;
  @override
  final List<Uri> storeLinks;
  final bool Function()? shouldDefer;
  Future<UpdateCheck>? _checking;
  bool _updating = false;
  bool _disposed = false;
  final _state = ValueNotifier(const UpdateState(UpdatePhase.idle));
  final _ready = StreamController<void>.broadcast();
  StreamSubscription<UpdateState>? _states;

  /// Counts the states, to tell whether a check is older than the latest one.
  int _revision = 0;

  @override
  bool get isDeferred => shouldDefer?.call() ?? false;

  /// Stays [UpdatePhase.idle] for an adapter that is not a
  /// [StagedUpdateAdapter].
  @override
  ValueListenable<UpdateState> get state {
    _watch();
    return _state;
  }

  @override
  Stream<void> get downloadReady {
    if (adapter is! StagedUpdateAdapter) return const Stream.empty();
    _watch();
    return _ready.stream;
  }

  bool get _active => switch (_state.value.phase) {
    UpdatePhase.pending ||
    UpdatePhase.downloading ||
    UpdatePhase.installing => true,
    _ => false,
  };

  void _watch() {
    final store = adapter;
    if (_disposed || _states != null || store is! StagedUpdateAdapter) return;
    // A broken progress stream must not break checks or installation.
    _states = store.states.listen(_setState, onError: (Object _) {});
  }

  void _setState(UpdateState next, {bool announce = true}) {
    if (_disposed) return;
    _revision++;
    final wasDownloaded = _state.value.phase == UpdatePhase.downloaded;
    _state.value = next;
    if (announce && !wasDownloaded && next.phase == UpdatePhase.downloaded) {
      _ready.add(null);
    }
  }

  /// Android checks can also run from a headless Workmanager callback.
  @override
  Future<UpdateCheck> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<UpdateCheck> _check() async {
    try {
      final revision = _revision;
      final result =
          await adapter?.check() ?? _result(UpdateStatus.unsupported);
      _observe(result.status, current: revision == _revision);
      return result;
    } catch (error, stackTrace) {
      _fail(UpdateOperation.check, error, stackTrace);
    }
  }

  /// Whether the answer of a check also replaces a `pending` or `downloading`
  /// phase, whose end this instance may have missed. Not while a request it
  /// made is running, nor when a state arrived after the check started.
  bool _abandoned(bool current) {
    final store = adapter;
    return current &&
        !_updating &&
        !(store is _RequestTracking &&
            (store as _RequestTracking).isRequestRunning) &&
        (_state.value.phase == UpdatePhase.pending ||
            _state.value.phase == UpdatePhase.downloading);
  }

  void _observe(UpdateStatus status, {required bool current}) {
    if (adapter is! StagedUpdateAdapter) return;
    if (status == UpdateStatus.readyToInstall &&
        (!_active || _abandoned(current))) {
      _setState(const UpdateState(UpdatePhase.downloaded, progress: 1));
    } else if (status == UpdateStatus.downloading) {
      if (!_active) _setState(const UpdateState(UpdatePhase.downloading));
      _watch();
    } else if (status == UpdateStatus.upToDate && !_active ||
        status == UpdateStatus.available && _abandoned(current)) {
      _setState(const UpdateState(UpdatePhase.idle));
    }
  }

  /// Re-evaluates the host's policy before acting.
  @override
  Future<UpdateAction> update(UpdateCheck offer) async {
    if (isDeferred || _updating || _active) return UpdateAction.deferred;
    if (offer.status != UpdateStatus.available &&
        offer.status != UpdateStatus.readyToInstall) {
      return UpdateAction.unsupported;
    }
    if (!offer.canUpdateInApp) return openStore();
    _updating = true;
    try {
      return await adapter?.update(offer) ?? UpdateAction.unsupported;
    } catch (error, stackTrace) {
      _fail(UpdateOperation.update, error, stackTrace);
    } finally {
      _updating = false;
    }
  }

  @override
  Future<UpdateAction> download(UpdateCheck offer) async {
    final store = adapter;
    _watch();
    if (isDeferred || _updating || _active) return UpdateAction.deferred;
    if (store is! StagedUpdateAdapter ||
        offer.status != UpdateStatus.available ||
        !offer.canUpdateInApp) {
      return UpdateAction.unsupported;
    }
    _updating = true;
    final previous = _state.value;
    _setState(const UpdateState(UpdatePhase.pending));
    final UpdateAction action;
    try {
      action = await store.download(offer);
    } catch (error, stackTrace) {
      if (_active) _setState(const UpdateState(UpdatePhase.failed));
      _fail(UpdateOperation.download, error, stackTrace);
    } finally {
      _updating = false;
    }
    // An adapter need not emit a state for a request that never started.
    if (_active) {
      switch (action) {
        case UpdateAction.cancelled:
          _setState(const UpdateState(UpdatePhase.cancelled));
        case UpdateAction.unsupported:
          _setState(const UpdateState(UpdatePhase.idle));
        case UpdateAction.deferred:
          _setState(previous, announce: false);
        case UpdateAction.downloadStarted ||
            UpdateAction.installationRequested ||
            UpdateAction.storeOpened:
          break;
      }
    }
    return action;
  }

  @override
  Future<UpdateAction> install(UpdateCheck offer) async {
    final store = adapter;
    _watch();
    if (isDeferred || _updating || _active) return UpdateAction.deferred;
    final downloaded =
        offer.status == UpdateStatus.readyToInstall ||
        (offer.status == UpdateStatus.available &&
            _state.value.phase == UpdatePhase.downloaded);
    if (store is! StagedUpdateAdapter || !downloaded) {
      return UpdateAction.unsupported;
    }
    _updating = true;
    _setState(const UpdateState(UpdatePhase.installing));
    // The download is still there after a failure, so the user can try again.
    const downloadedAgain = UpdateState(UpdatePhase.downloaded, progress: 1);
    final UpdateAction action;
    try {
      action = await store.install(offer);
    } catch (error, stackTrace) {
      if (_active) _setState(downloadedAgain, announce: false);
      _fail(UpdateOperation.install, error, stackTrace);
    } finally {
      _updating = false;
    }
    if (action != UpdateAction.installationRequested && _active) {
      _setState(
        action == UpdateAction.unsupported
            ? const UpdateState(UpdatePhase.idle)
            : downloadedAgain,
        announce: false,
      );
    }
    return action;
  }

  /// Releases the state listeners. Needed only if the instance is replaced.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_states?.cancel());
    unawaited(_ready.close());
    _state.dispose();
  }

  /// Tries the native Store client first, followed by the web listing.
  @override
  Future<UpdateAction> openStore() async {
    if (isDeferred) return UpdateAction.deferred;
    if (storeLinks.isEmpty) return UpdateAction.unsupported;
    Object cause = StateError('No store listing could be opened');
    var trace = StackTrace.current;
    for (final uri in storeLinks) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return UpdateAction.storeOpened;
        }
      } catch (error, stackTrace) {
        // The next URI can still work if the Store client is unavailable.
        cause = error;
        trace = stackTrace;
      }
      if (isDeferred) return UpdateAction.deferred;
    }
    _fail(UpdateOperation.openStore, cause, trace);
  }

  /// An [AppUpdateException] of [openStore] passes through [update] as it is.
  static Never _fail(
    UpdateOperation operation,
    Object error,
    StackTrace stackTrace,
  ) => Error.throwWithStackTrace(
    error is AppUpdateException ? error : AppUpdateException(operation, error),
    stackTrace,
  );
}

UpdateCheck _result(
  UpdateStatus status, {
  String? version,
  bool canUpdateInApp = false,
}) => (status: status, version: version, canUpdateInApp: canUpdateInApp);

class _OfficialStoreAdapter implements StagedUpdateAdapter, _RequestTracking {
  _OfficialStoreAdapter({required this.android, this.markerStore});

  static const _channel = MethodChannel('dev.nimvello/app_updates');

  /// Windows states. Static because the channel has a single Dart handler.
  static final _windows = StreamController<UpdateState>.broadcast();

  final bool android;
  final UpdateMarkerStore? markerStore;
  String? _marker;

  /// Windows requests that have not been answered. A check there says
  /// `available` while the Store downloads.
  int _requests = 0;

  @override
  bool get isRequestRunning => _requests > 0;

  @override
  Stream<UpdateState> get states {
    if (android) {
      return InAppUpdateFlutter().installStateStreamAndroid
          .map(_playState)
          .where((state) => state != null)
          .cast<UpdateState>();
    }
    _listenToWindows();
    return _windows.stream;
  }

  static void _listenToWindows() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'state') return;
      final data = call.arguments as Map<Object?, Object?>;
      final progress = (data['progress']! as num).toDouble().clamp(0.0, 1.0);
      if (data['operation'] == 'download') {
        _windows.add(
          progress > 0
              ? UpdateState(UpdatePhase.downloading, progress: progress)
              : const UpdateState(UpdatePhase.pending),
        );
        return;
      }
      // Download-and-install uses 0 to 0.8 for any download still needed.
      _windows.add(
        data['deploying'] != true && progress > 0 && progress < 0.8
            ? UpdateState(UpdatePhase.downloading, progress: progress / 0.8)
            : const UpdateState(UpdatePhase.installing),
      );
    });
  }

  static UpdateState? _playState(
    InstallStateAndroid event,
  ) => switch (event.status) {
    InstallStatusAndroid.pending => const UpdateState(UpdatePhase.pending),
    InstallStatusAndroid.downloading => UpdateState(
      UpdatePhase.downloading,
      progress: event.totalBytesToDownload > 0
          ? (event.bytesDownloaded / event.totalBytesToDownload).clamp(0.0, 1.0)
          : null,
    ),
    InstallStatusAndroid.downloaded => const UpdateState(
      UpdatePhase.downloaded,
      progress: 1,
    ),
    InstallStatusAndroid.installing => const UpdateState(
      UpdatePhase.installing,
    ),
    InstallStatusAndroid.installed => const UpdateState(UpdatePhase.idle),
    InstallStatusAndroid.failed => const UpdateState(UpdatePhase.failed),
    InstallStatusAndroid.canceled => const UpdateState(UpdatePhase.cancelled),
    InstallStatusAndroid.unknown => null,
  };

  Future<String?> _readMarker() async {
    try {
      return await markerStore?.read() ?? _marker;
    } catch (_) {
      return _marker;
    }
  }

  Future<void> _writeMarker(String? marker) async {
    _marker = marker;
    try {
      await markerStore?.write(marker);
    } catch (_) {
      // The marker then lasts only for this instance.
    }
  }

  @override
  Future<UpdateCheck> check() async {
    final info = await _channel.invokeMapMethod<String, Object?>('check');
    var status = switch (info?['status']) {
      'available' => UpdateStatus.available,
      'downloading' => UpdateStatus.downloading,
      'readyToInstall' => UpdateStatus.readyToInstall,
      'upToDate' => UpdateStatus.upToDate,
      'unsupported' => UpdateStatus.unsupported,
      _ => throw StateError('Unexpected store update response: $info'),
    };
    if (!android) {
      final marker = await _readMarker();
      if (marker != null) {
        if (marker != info?['package'] || status == UpdateStatus.upToDate) {
          await _writeMarker(null);
        } else if (status == UpdateStatus.available) {
          status = UpdateStatus.readyToInstall;
        }
      }
    }
    return _result(
      status,
      version: info?['version'] as String?,
      canUpdateInApp: info?['canUpdateInApp'] == true,
    );
  }

  @override
  Future<UpdateAction> update(UpdateCheck offer) async {
    if (android) {
      if (offer.status == UpdateStatus.readyToInstall) return install(offer);
      return download(offer);
    }
    try {
      return switch (await _channel.invokeMethod<String>('update')) {
        'installationRequested' => UpdateAction.installationRequested,
        'cancelled' => UpdateAction.cancelled,
        'unsupported' => UpdateAction.unsupported,
        final other => throw StateError('The Store update failed: $other'),
      };
    } on PlatformException catch (error) {
      if (error.code == 'store_busy') return UpdateAction.deferred;
      rethrow;
    }
  }

  @override
  Future<UpdateAction> download(UpdateCheck offer) async {
    if (android) {
      try {
        return switch (await InAppUpdateFlutter()
            .startFlexibleUpdateAndroid()) {
          UpdateResultAndroid.success => UpdateAction.downloadStarted,
          UpdateResultAndroid.userCanceled => UpdateAction.cancelled,
          UpdateResultAndroid.inAppUpdateFailed => throw StateError(
            'Play could not start the update',
          ),
        };
      } on PlatformException catch (error) {
        if (error.code == 'ALREADY_RUNNING') return UpdateAction.deferred;
        rethrow;
      }
    }
    _listenToWindows();
    // Return once bytes arrive; a refusal is only known from the reply.
    final started = Completer<UpdateAction>();
    final progress = _windows.stream.listen((state) {
      if (state.phase == UpdatePhase.downloading && !started.isCompleted) {
        started.complete(UpdateAction.downloadStarted);
      }
    });
    unawaited(
      _invokeWindows('download').then(
        (action) {
          unawaited(progress.cancel());
          if (!started.isCompleted) started.complete(action);
        },
        onError: (Object error, StackTrace stackTrace) {
          unawaited(progress.cancel());
          // Once the download started, its state reports the failure.
          if (!started.isCompleted) started.completeError(error, stackTrace);
        },
      ),
    );
    return started.future;
  }

  @override
  Future<UpdateAction> install(UpdateCheck offer) async {
    if (android) {
      await InAppUpdateFlutter().completeUpdateAndroid();
      return UpdateAction.installationRequested;
    }
    _listenToWindows();
    return _invokeWindows('install');
  }

  Future<UpdateAction> _invokeWindows(String method) async {
    final downloading = method == 'download';
    _requests++;
    try {
      final reply = await _channel.invokeMapMethod<String, Object?>(method);
      switch (reply?['outcome']) {
        case 'downloaded' when downloading:
          await _writeMarker(reply?['package'] as String?);
          _windows.add(const UpdateState(UpdatePhase.downloaded, progress: 1));
          return UpdateAction.downloadStarted;
        case 'installationRequested' when !downloading:
          return UpdateAction.installationRequested;
        case 'cancelled':
          if (downloading) {
            _windows.add(const UpdateState(UpdatePhase.cancelled));
          }
          return UpdateAction.cancelled;
        case 'upToDate':
          await _writeMarker(null);
          _windows.add(const UpdateState(UpdatePhase.idle));
          return UpdateAction.unsupported;
        case 'unsupported':
          _windows.add(const UpdateState(UpdatePhase.idle));
          return UpdateAction.unsupported;
      }
      throw StateError('The Store $method failed: $reply');
    } catch (error) {
      if (error is PlatformException && error.code == 'store_busy') {
        return UpdateAction.deferred;
      }
      if (downloading) _windows.add(const UpdateState(UpdatePhase.failed));
      rethrow;
    } finally {
      _requests--;
    }
  }
}
