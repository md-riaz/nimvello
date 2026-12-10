import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update_flutter/in_app_update_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum UpdateStatus {
  available,
  downloading,
  readyToInstall,
  upToDate,
  unsupported,
  failed,
}

enum UpdateAction {
  downloadStarted,
  installationRequested,
  storeOpened,
  cancelled,
  deferred,
  unsupported,
  failed,
}

typedef UpdateCheck = ({
  UpdateStatus status,
  String? version,
  bool canUpdateInApp,
  Object? error,
});

abstract interface class StoreUpdateAdapter {
  Future<UpdateCheck> check();
  Future<UpdateAction> update(UpdateCheck offer);
}

/// Official-store updates. The host owns scheduling and interruption policy.
class NimvelloAppUpdates {
  NimvelloAppUpdates({
    required this.adapter,
    this.storeLinks = const [],
    this.shouldDefer,
  });

  factory NimvelloAppUpdates.official({
    String? androidPackageName,
    String? microsoftProductId,
    bool Function()? shouldDefer,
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
        _OfficialStoreAdapter(android: false),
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
    return NimvelloAppUpdates(
      adapter: adapter,
      storeLinks: links,
      shouldDefer: shouldDefer,
    );
  }

  final StoreUpdateAdapter? adapter;
  final List<Uri> storeLinks;
  final bool Function()? shouldDefer;
  Future<UpdateCheck>? _checking;
  bool _updating = false;

  bool get isDeferred => shouldDefer?.call() ?? false;

  /// Android emits when a flexible download is ready. Call [check] on resume
  /// to recover a download that finished while the app was away.
  Stream<void> get downloadReady {
    final store = adapter;
    if (store is! _OfficialStoreAdapter || !store.android) {
      return const Stream.empty();
    }
    return InAppUpdateFlutter().installStateStreamAndroid
        .where((event) => event.status == InstallStatusAndroid.downloaded)
        .map<void>((_) {});
  }

  /// Android checks can also run from a headless Workmanager callback.
  Future<UpdateCheck> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<UpdateCheck> _check() async {
    try {
      return await adapter?.check() ?? _result(UpdateStatus.unsupported);
    } catch (error) {
      return _result(UpdateStatus.failed, error: error);
    }
  }

  /// Call from the foreground. Re-evaluates the host's policy before acting.
  Future<UpdateAction> update(UpdateCheck offer) async {
    if (isDeferred || _updating) return UpdateAction.deferred;
    if (offer.status != UpdateStatus.available &&
        offer.status != UpdateStatus.readyToInstall) {
      return UpdateAction.unsupported;
    }
    if (!offer.canUpdateInApp) return openStore();
    _updating = true;
    try {
      return await adapter?.update(offer) ?? UpdateAction.unsupported;
    } catch (_) {
      return UpdateAction.failed;
    } finally {
      _updating = false;
    }
  }

  /// Tries the native Store client first, followed by the web listing.
  Future<UpdateAction> openStore() async {
    if (isDeferred) return UpdateAction.deferred;
    if (storeLinks.isEmpty) return UpdateAction.unsupported;
    for (final uri in storeLinks) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return UpdateAction.storeOpened;
        }
      } catch (_) {
        // The next URI can still work if the Store client is unavailable.
      }
      if (isDeferred) return UpdateAction.deferred;
    }
    return UpdateAction.failed;
  }
}

UpdateCheck _result(
  UpdateStatus status, {
  String? version,
  bool canUpdateInApp = false,
  Object? error,
}) => (
  status: status,
  version: version,
  canUpdateInApp: canUpdateInApp,
  error: error,
);

class _OfficialStoreAdapter implements StoreUpdateAdapter {
  _OfficialStoreAdapter({required this.android});

  static const _channel = MethodChannel('dev.nimvello/app_updates');
  final bool android;

  @override
  Future<UpdateCheck> check() async {
    final info = await _channel.invokeMapMethod<String, Object?>('check');
    final status = switch (info?['status']) {
      'available' => UpdateStatus.available,
      'downloading' => UpdateStatus.downloading,
      'readyToInstall' => UpdateStatus.readyToInstall,
      'upToDate' => UpdateStatus.upToDate,
      'unsupported' => UpdateStatus.unsupported,
      _ => throw StateError('Unexpected store update response: $info'),
    };
    return _result(
      status,
      version: info?['version'] as String?,
      canUpdateInApp: info?['canUpdateInApp'] == true,
    );
  }

  @override
  Future<UpdateAction> update(UpdateCheck offer) async {
    if (android) {
      final play = InAppUpdateFlutter();
      if (offer.status == UpdateStatus.readyToInstall) {
        await play.completeUpdateAndroid();
        return UpdateAction.installationRequested;
      }
      return switch (await play.startFlexibleUpdateAndroid()) {
        UpdateResultAndroid.success => UpdateAction.downloadStarted,
        UpdateResultAndroid.userCanceled => UpdateAction.cancelled,
        UpdateResultAndroid.inAppUpdateFailed => UpdateAction.failed,
      };
    }
    return switch (await _channel.invokeMethod<String>('update')) {
      'installationRequested' => UpdateAction.installationRequested,
      'cancelled' => UpdateAction.cancelled,
      'unsupported' => UpdateAction.unsupported,
      _ => UpdateAction.failed,
    };
  }
}

typedef NimvelloUpdateStatus = UpdateStatus;
typedef NimvelloUpdateAction = UpdateAction;
typedef NimvelloUpdateCheck = UpdateCheck;
typedef NimvelloStoreUpdateAdapter = StoreUpdateAdapter;
