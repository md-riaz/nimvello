import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ports.dart';
import '../startup.dart';

/// [PowerPort] over the package's native Windows plugin, which forwards
/// `WM_POWERBROADCAST`. [start] returns `false` on other platforms.
class PowerStateMonitorAdapter implements PowerPort {
  PowerStateMonitorAdapter({
    @visibleForTesting this._isWindows = _defaultIsWindows,
  });

  static const _channel = MethodChannel(DesktopStartup.channelName);

  /// Separate from [_channel], because a channel has only one handler.
  static const _events = MethodChannel('${DesktopStartup.channelName}/power');

  static bool _defaultIsWindows() => Platform.isWindows;

  final bool Function() _isWindows;
  final StreamController<PowerSignal> _controller =
      StreamController<PowerSignal>.broadcast();

  @override
  Future<bool> start() async {
    if (!_isWindows()) return false;
    _events.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'suspending':
          _controller.add(PowerSignal.suspending);
        case 'resumed':
          _controller.add(PowerSignal.resumed);
      }
    });
    try {
      if (await _channel.invokeMethod<bool>('watchPower') ?? false) return true;
    } on MissingPluginException {
      // No native plugin, as in a test.
    } on PlatformException {
      // Reported as unsupported.
    }
    _events.setMethodCallHandler(null);
    return false;
  }

  @override
  Stream<PowerSignal> get signals => _controller.stream;

  @override
  Future<void> stop() async {
    _events.setMethodCallHandler(null);
    await _controller.close();
  }
}
