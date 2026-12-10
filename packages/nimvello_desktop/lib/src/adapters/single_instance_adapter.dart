import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:windows_single_instance/windows_single_instance.dart';

import '../ports.dart';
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

/// [SingleInstancePort] over `windows_single_instance`.
class WindowsSingleInstanceAdapter implements SingleInstancePort {
  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) async {
    if (!Platform.isWindows) return false;
    await WindowsSingleInstance.ensureSingleInstance(
      arguments,
      appId,
      onSecondWindow: onSecondaryLaunch,
    );
    return true;
  }
}
