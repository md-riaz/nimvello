import 'dart:async';

import 'package:get/get.dart';

import 'connectivity_source.dart';

/// Tracks device connectivity and notifies registered callbacks when the app
/// transitions from offline back to online (the moment it's safe to replay
/// queued writes).
class ConnectivityService extends GetxService {
  final ConnectivitySource source;
  final RxBool isOnline = true.obs;

  StreamSubscription<bool>? _subscription;
  final List<Future<void> Function()> _onOnlineCallbacks = [];

  bool _closed = false;
  Future<ConnectivityService>? _initializing;

  ConnectivityService(this.source);

  /// Seeds [isOnline] from the current connectivity state and starts
  /// listening for changes. Returns `this` for fluent chaining, mirroring
  /// `StorageService.init()`. The platform is asked once, however often this
  /// is called.
  Future<ConnectivityService> init() => _initializing ??= _init();

  /// Completes when [isOnline] has been checked, and asks for the check if
  /// nothing has yet. A failed check leaves the app counted as online.
  Future<void> checked() => init().then<void>((_) {}, onError: (Object _) {});

  Future<ConnectivityService> _init() async {
    try {
      final online = await source.isConnected();
      if (!_closed) isOnline.value = online;
    } finally {
      // Changes are still worth hearing of when the first look failed.
      if (!_closed) {
        _subscription ??= source.onConnectivityChanged.listen(_handleUpdate);
      }
    }
    return this;
  }

  /// Registers a callback invoked whenever connectivity transitions from
  /// offline to online.
  void onOnline(Future<void> Function() callback) {
    _onOnlineCallbacks.add(callback);
  }

  void _handleUpdate(bool online) {
    final wasOffline = !isOnline.value;
    isOnline.value = online;
    if (wasOffline && online) {
      for (final callback in List<Future<void> Function()>.from(
        _onOnlineCallbacks,
      )) {
        // Fire-and-forget: a slow/failing reconnect hook must not block
        // connectivity updates for the rest of the app.
        unawaited(callback());
      }
    }
  }

  @override
  void onClose() {
    _closed = true;
    _subscription?.cancel();
    _subscription = null;
    super.onClose();
  }
}
