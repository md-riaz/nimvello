import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ports.dart';
import '../session/session_ledger.dart';
import '../startup.dart';

/// [SessionEndPort] over the package's native Windows plugin, which handles
/// `WM_ENDSESSION`. It does nothing on other platforms.
class WindowsSessionEndAdapter implements SessionEndPort {
  /// [markerPath] is the file of the session marker.
  WindowsSessionEndAdapter({
    required this._markerPath,
    @visibleForTesting this._isWindows = _defaultIsWindows,
  });

  static const _channel = MethodChannel(DesktopStartup.channelName);
  static const _events = MethodChannel('${DesktopStartup.channelName}/session');

  static bool _defaultIsWindows() => Platform.isWindows;

  final Future<String> Function() _markerPath;
  final bool Function() _isWindows;
  late final Future<String> _path = _markerPath();
  late final StreamController<ExitIntent> _ending =
      StreamController<ExitIntent>.broadcast(onListen: _listen);

  @override
  Stream<ExitIntent> get ending => _ending.stream;

  void _listen() {
    if (!_isWindows()) return;
    _events.setMethodCallHandler((call) async {
      if (call.method != 'sessionEnding') return;
      final intent = ExitIntent.values.asNameMap()[call.arguments];
      if (intent != null) _ending.add(intent);
    });
  }

  @override
  Future<void> arm({
    required String shutdownMarker,
    required String closeAppMarker,
  }) async {
    if (!_isWindows()) return;
    await _invoke('armSessionEnd', {
      'path': await _path,
      'shutdownMarker': shutdownMarker,
      'closeAppMarker': closeAppMarker,
    });
  }

  @override
  Future<void> disarm() async {
    if (_isWindows()) await _invoke('disarmSessionEnd');
  }

  Future<void> _invoke(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // No native plugin, as in a test.
    }
  }
}
