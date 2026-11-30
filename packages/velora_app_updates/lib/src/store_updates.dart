import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update_flutter/in_app_update_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum VeloraUpdateStatus {
  available,
  downloading,
  readyToInstall,
  upToDate,
  unsupported,
  failed,
}

enum VeloraUpdateAction {
  downloadStarted,
  installationRequested,
  storeOpened,
  cancelled,
  deferred,
  unsupported,
  failed,
}

typedef VeloraUpdateCheck = ({
  VeloraUpdateStatus status,
  String? version,
  bool canUpdateInApp,
  Object? error,
});

abstract interface class VeloraStoreUpdateAdapter {
  Future<VeloraUpdateCheck> check();
  Future<VeloraUpdateAction> update(VeloraUpdateCheck offer);
}

/// Official-store updates. The host owns scheduling and interruption policy.
class VeloraAppUpdates {
  VeloraAppUpdates({
    required this.adapter,
    this.storeLinks = const [],
    this.shouldDefer,
  });

  factory VeloraAppUpdates.official({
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
    return VeloraAppUpdates(
      adapter: adapter,
      storeLinks: links,
      shouldDefer: shouldDefer,
    );
  }

  final VeloraStoreUpdateAdapter? adapter;
  final List<Uri> storeLinks;
  final bool Function()? shouldDefer;
  Future<VeloraUpdateCheck>? _checking;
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
  Future<VeloraUpdateCheck> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<VeloraUpdateCheck> _check() async {
    try {
      return await adapter?.check() ?? _result(VeloraUpdateStatus.unsupported);
    } catch (error) {
      return _result(VeloraUpdateStatus.failed, error: error);
    }
  }

  /// Call from the foreground. Re-evaluates the host's policy before acting.
  Future<VeloraUpdateAction> update(VeloraUpdateCheck offer) async {
    if (isDeferred || _updating) return VeloraUpdateAction.deferred;
    if (offer.status != VeloraUpdateStatus.available &&
        offer.status != VeloraUpdateStatus.readyToInstall) {
      return VeloraUpdateAction.unsupported;
    }
    if (!offer.canUpdateInApp) return openStore();
    _updating = true;
    try {
      return await adapter?.update(offer) ?? VeloraUpdateAction.unsupported;
    } catch (_) {
      return VeloraUpdateAction.failed;
    } finally {
      _updating = false;
    }
  }

  /// Tries the native Store client first, followed by the web listing.
  Future<VeloraUpdateAction> openStore() async {
    if (isDeferred) return VeloraUpdateAction.deferred;
    if (storeLinks.isEmpty) return VeloraUpdateAction.unsupported;
    for (final uri in storeLinks) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return VeloraUpdateAction.storeOpened;
        }
      } catch (_) {
        // The next URI can still work if the Store client is unavailable.
      }
      if (isDeferred) return VeloraUpdateAction.deferred;
    }
    return VeloraUpdateAction.failed;
  }
}

VeloraUpdateCheck _result(
  VeloraUpdateStatus status, {
  String? version,
  bool canUpdateInApp = false,
  Object? error,
}) => (
  status: status,
  version: version,
  canUpdateInApp: canUpdateInApp,
  error: error,
);

class _OfficialStoreAdapter implements VeloraStoreUpdateAdapter {
  _OfficialStoreAdapter({required this.android});

  static const _channel = MethodChannel('dev.velora/app_updates');
  final bool android;

  @override
  Future<VeloraUpdateCheck> check() async {
    final info = await _channel.invokeMapMethod<String, Object?>('check');
    final status = switch (info?['status']) {
      'available' => VeloraUpdateStatus.available,
      'downloading' => VeloraUpdateStatus.downloading,
      'readyToInstall' => VeloraUpdateStatus.readyToInstall,
      'upToDate' => VeloraUpdateStatus.upToDate,
      'unsupported' => VeloraUpdateStatus.unsupported,
      _ => throw StateError('Unexpected store update response: $info'),
    };
    return _result(
      status,
      version: info?['version'] as String?,
      canUpdateInApp: info?['canUpdateInApp'] == true,
    );
  }

  @override
  Future<VeloraUpdateAction> update(VeloraUpdateCheck offer) async {
    if (android) {
      final play = InAppUpdateFlutter();
      if (offer.status == VeloraUpdateStatus.readyToInstall) {
        await play.completeUpdateAndroid();
        return VeloraUpdateAction.installationRequested;
      }
      return switch (await play.startFlexibleUpdateAndroid()) {
        UpdateResultAndroid.success => VeloraUpdateAction.downloadStarted,
        UpdateResultAndroid.userCanceled => VeloraUpdateAction.cancelled,
        UpdateResultAndroid.inAppUpdateFailed => VeloraUpdateAction.failed,
      };
    }
    return switch (await _channel.invokeMethod<String>('update')) {
      'installationRequested' => VeloraUpdateAction.installationRequested,
      'cancelled' => VeloraUpdateAction.cancelled,
      'unsupported' => VeloraUpdateAction.unsupported,
      _ => VeloraUpdateAction.failed,
    };
  }
}
