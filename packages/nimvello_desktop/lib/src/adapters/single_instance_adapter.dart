import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:windows_single_instance/windows_single_instance.dart';

import '../ports.dart';
import '../startup.dart';
import 'single_instance/macos.dart';

export 'single_instance/macos.dart';

/// Platform-selecting [SingleInstancePort] across desktop OSes.
///
/// Uses [WindowsSingleInstanceAdapter] on Windows and
/// [MacosSingleInstanceAdapter] on macOS; returns `false` on unsupported
/// platforms (e.g. Linux).
class SingleInstanceAdapter implements SingleInstancePort {
  SingleInstanceAdapter({
    SingleInstancePort? windows,
    SingleInstancePort? macos,
    @visibleForTesting bool Function()? isWindows,
    @visibleForTesting bool Function()? isMacOS,
  }) : _windows = windows ?? WindowsSingleInstanceAdapter(),
       _macos = macos ?? MacosSingleInstanceAdapter(),
       _isWindows = isWindows ?? _defaultIsWindows,
       _isMacOS = isMacOS ?? _defaultIsMacOS;

  final SingleInstancePort _windows;
  final SingleInstancePort _macos;
  final bool Function() _isWindows;
  final bool Function() _isMacOS;

  static bool _defaultIsWindows() => Platform.isWindows;
  static bool _defaultIsMacOS() => Platform.isMacOS;

  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) {
    if (_isWindows()) {
      return _windows.ensure(
        appId: appId,
        arguments: arguments,
        onSecondaryLaunch: onSecondaryLaunch,
      );
    }
    if (_isMacOS()) {
      return _macos.ensure(
        appId: appId,
        arguments: arguments,
        onSecondaryLaunch: onSecondaryLaunch,
      );
    }
    return Future<bool>.value(false);
  }
}

/// [SingleInstancePort] for Windows.
///
/// When the runner calls `NimvelloStartupBegin`, it has already decided which
/// process owns the app, before the engine started, and this only connects the
/// later launches to Dart. Any other runner gets `windows_single_instance`,
/// which decides here, after a second copy has started its engine.
class WindowsSingleInstanceAdapter implements SingleInstancePort {
  WindowsSingleInstanceAdapter({
    this._channel = const MethodChannel(DesktopStartup.channelName),
    @visibleForTesting this._isWindows = _defaultIsWindows,
    @visibleForTesting this._claimWithoutRunner = _defaultClaimWithoutRunner,
  });

  final MethodChannel _channel;
  final bool Function() _isWindows;
  final Future<void> Function(
    String appId,
    List<String> arguments,
    void Function(List<String> arguments) onSecondaryLaunch,
  )
  _claimWithoutRunner;

  static bool _defaultIsWindows() => Platform.isWindows;

  static Future<void> _defaultClaimWithoutRunner(
    String appId,
    List<String> arguments,
    void Function(List<String> arguments) onSecondaryLaunch,
  ) => WindowsSingleInstance.ensureSingleInstance(
    arguments,
    appId,
    onSecondWindow: onSecondaryLaunch,
  );

  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) async {
    if (!_isWindows()) return false;
    // Before the claim, because launches from during startup follow at once.
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onSecondaryLaunch') return;
      onSecondaryLaunch((call.arguments as List<Object?>).cast<String>());
    });
    if (await _claimFromRunner(appId)) return true;
    _channel.setMethodCallHandler(null);
    await _claimWithoutRunner(appId, arguments, onSecondaryLaunch);
    return true;
  }

  Future<bool> _claimFromRunner(String appId) async {
    try {
      return await _channel.invokeMethod<bool>('claimInstance', appId) ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
