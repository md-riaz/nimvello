import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;

import '../../ports.dart';

/// [SingleInstancePort] for macOS.
///
/// Uses `nativeapi`'s POSIX single-instance lock and Unix domain socket for
/// cross-process argument forwarding, and coordinates with the macOS native
/// plugin channel (`nimvello_desktop/macos`) for `NSRunningApplication`
/// activation on duplicate launches and `kAEReopenApplication` reopen events.
class MacosSingleInstanceAdapter implements SingleInstancePort {
  MacosSingleInstanceAdapter({
    MethodChannel? channel,
    @visibleForTesting bool Function()? isMacOS,
    @visibleForTesting
    bool Function(String appId, List<String> arguments)? requestLock,
    @visibleForTesting
    int Function(void Function(List<String> arguments) onSecondaryLaunch)?
    addSecondInstanceListener,
    @visibleForTesting
    void Function(int listenerId)? removeSecondInstanceListener,
    @visibleForTesting void Function()? releaseLock,
    @visibleForTesting void Function(int exitCode)? exitProcess,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _isMacOS = isMacOS ?? _defaultIsMacOS,
       _requestLock =
           requestLock ??
           nativeapi.Application.instance.requestSingleInstanceLock,
       _addSecondInstanceListener =
           addSecondInstanceListener ?? _defaultAddSecondInstanceListener,
       _removeSecondInstanceListener =
           removeSecondInstanceListener ??
           nativeapi.Application.instance.removeListener,
       _releaseLock =
           releaseLock ??
           nativeapi.Application.instance.releaseSingleInstanceLock,
       _exitProcess = exitProcess ?? exit;

  static const channelName = 'nimvello_desktop/macos';

  final MethodChannel _channel;
  final bool Function() _isMacOS;
  final bool Function(String appId, List<String> arguments) _requestLock;
  final int Function(void Function(List<String> arguments) onSecondaryLaunch)
  _addSecondInstanceListener;
  final void Function(int listenerId) _removeSecondInstanceListener;
  final void Function() _releaseLock;
  final void Function(int exitCode) _exitProcess;

  int? _listenerId;
  bool _ownsLock = false;
  void Function(List<String> arguments)? _onSecondaryLaunch;

  static bool _defaultIsMacOS() => Platform.isMacOS;

  static int _defaultAddSecondInstanceListener(
    void Function(List<String> arguments) onSecondaryLaunch,
  ) {
    return nativeapi.Application.instance.addListener((event) {
      if (event is nativeapi.ApplicationSecondInstanceEvent) {
        onSecondaryLaunch(event.arguments);
      }
    });
  }

  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) async {
    if (!_isMacOS() || appId.isEmpty) return false;

    final previousListenerId = _listenerId;
    if (previousListenerId != null) {
      _removeSecondInstanceListener(previousListenerId);
      _listenerId = null;
    }

    final listenerId = _addSecondInstanceListener(onSecondaryLaunch);
    final bool acquired;
    try {
      acquired = _requestLock(appId, arguments);
    } on Object {
      _removeSecondInstanceListener(listenerId);
      rethrow;
    }

    if (!acquired) {
      _removeSecondInstanceListener(listenerId);
      await _activateRunningInstance(appId);
      _exitProcess(0);
      return false;
    }

    _listenerId = listenerId;
    _ownsLock = true;
    _onSecondaryLaunch = onSecondaryLaunch;
    _bindReopenChannel();
    return true;
  }

  void _bindReopenChannel() {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onReopen') {
          _onSecondaryLaunch?.call(const []);
        }
      });
    } on Object {
      // Headless or pure-Dart contexts without ServicesBinding still retain
      // POSIX single-instance locking and argument forwarding.
    }
  }

  Future<void> _activateRunningInstance(String appId) async {
    try {
      await _channel.invokeMethod<bool>('activateRunningInstance', {
        'appId': appId,
      });
    } on MissingPluginException {
      // No native macOS plugin registered (e.g. headless test).
    } on PlatformException {
      // Activation failure must not prevent the duplicate process from exiting.
    } on Object {
      // Ignore missing ServicesBinding in pure-Dart contexts.
    }
  }

  /// Releases the single-instance lock and clears native listeners.
  Future<void> dispose() async {
    final listenerId = _listenerId;
    _listenerId = null;
    if (listenerId != null) {
      _removeSecondInstanceListener(listenerId);
    }
    _onSecondaryLaunch = null;
    try {
      _channel.setMethodCallHandler(null);
    } on Object {
      // Ignore when ServicesBinding is unavailable.
    }
    if (_ownsLock) {
      _ownsLock = false;
      _releaseLock();
    }
  }
}
