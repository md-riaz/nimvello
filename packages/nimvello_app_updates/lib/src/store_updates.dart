import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:in_app_update_flutter/in_app_update_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

enum NimvelloUpdateStatus {
  available,
  downloading,
  readyToInstall,
  upToDate,
  unsupported,
  failed,
}

enum NimvelloUpdateAction {
  downloadStarted,
  installationRequested,
  storeOpened,
  cancelled,
  deferred,
  unsupported,
  failed,
}

typedef NimvelloUpdateCheck = ({
  NimvelloUpdateStatus status,
  String? version,
  bool canUpdateInApp,
  Object? error,
});

abstract interface class NimvelloStoreUpdateAdapter {
  Future<NimvelloUpdateCheck> check();
  Future<NimvelloUpdateAction> update(NimvelloUpdateCheck offer);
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

  final NimvelloStoreUpdateAdapter? adapter;
  final List<Uri> storeLinks;
  final bool Function()? shouldDefer;
  Future<NimvelloUpdateCheck>? _checking;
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
  Future<NimvelloUpdateCheck> check() =>
      _checking ??= _check().whenComplete(() => _checking = null);

  Future<NimvelloUpdateCheck> _check() async {
    try {
      return await adapter?.check() ??
          _result(NimvelloUpdateStatus.unsupported);
    } catch (error) {
      return _result(NimvelloUpdateStatus.failed, error: error);
    }
  }

  /// Call from the foreground. Re-evaluates the host's policy before acting.
  Future<NimvelloUpdateAction> update(NimvelloUpdateCheck offer) async {
    if (isDeferred || _updating) return NimvelloUpdateAction.deferred;
    if (offer.status != NimvelloUpdateStatus.available &&
        offer.status != NimvelloUpdateStatus.readyToInstall) {
      return NimvelloUpdateAction.unsupported;
    }
    if (!offer.canUpdateInApp) return openStore();
    _updating = true;
    try {
      return await adapter?.update(offer) ?? NimvelloUpdateAction.unsupported;
    } catch (_) {
      return NimvelloUpdateAction.failed;
    } finally {
      _updating = false;
    }
  }

  /// Tries the native Store client first, followed by the web listing.
  Future<NimvelloUpdateAction> openStore() async {
    if (isDeferred) return NimvelloUpdateAction.deferred;
    if (storeLinks.isEmpty) return NimvelloUpdateAction.unsupported;
    for (final uri in storeLinks) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return NimvelloUpdateAction.storeOpened;
        }
      } catch (_) {
        // The next URI can still work if the Store client is unavailable.
      }
      if (isDeferred) return NimvelloUpdateAction.deferred;
    }
    return NimvelloUpdateAction.failed;
  }
}

NimvelloUpdateCheck _result(
  NimvelloUpdateStatus status, {
  String? version,
  bool canUpdateInApp = false,
  Object? error,
}) => (
  status: status,
  version: version,
  canUpdateInApp: canUpdateInApp,
  error: error,
);

class _OfficialStoreAdapter implements NimvelloStoreUpdateAdapter {
  _OfficialStoreAdapter({required this.android});

  static const _channel = MethodChannel('dev.nimvello/app_updates');
  final bool android;

  @override
  Future<NimvelloUpdateCheck> check() async {
    final info = await _channel.invokeMapMethod<String, Object?>('check');
    final status = switch (info?['status']) {
      'available' => NimvelloUpdateStatus.available,
      'downloading' => NimvelloUpdateStatus.downloading,
      'readyToInstall' => NimvelloUpdateStatus.readyToInstall,
      'upToDate' => NimvelloUpdateStatus.upToDate,
      'unsupported' => NimvelloUpdateStatus.unsupported,
      _ => throw StateError('Unexpected store update response: $info'),
    };
    return _result(
      status,
      version: info?['version'] as String?,
      canUpdateInApp: info?['canUpdateInApp'] == true,
    );
  }

  @override
  Future<NimvelloUpdateAction> update(NimvelloUpdateCheck offer) async {
    if (android) {
      final play = InAppUpdateFlutter();
      if (offer.status == NimvelloUpdateStatus.readyToInstall) {
        await play.completeUpdateAndroid();
        return NimvelloUpdateAction.installationRequested;
      }
      return switch (await play.startFlexibleUpdateAndroid()) {
        UpdateResultAndroid.success => NimvelloUpdateAction.downloadStarted,
        UpdateResultAndroid.userCanceled => NimvelloUpdateAction.cancelled,
        UpdateResultAndroid.inAppUpdateFailed => NimvelloUpdateAction.failed,
      };
    }
    return switch (await _channel.invokeMethod<String>('update')) {
      'installationRequested' => NimvelloUpdateAction.installationRequested,
      'cancelled' => NimvelloUpdateAction.cancelled,
      'unsupported' => NimvelloUpdateAction.unsupported,
      _ => NimvelloUpdateAction.failed,
    };
  }
}
