import 'dart:io';

import '../permissions/macos.dart';
import '../permissions/permissions.dart';
import '../permissions/windows.dart';

/// Platform-selecting [PermissionPort] that delegates to
/// [MacOsPermissionAdapter] on macOS, [WindowsPermissionAdapter] on Windows,
/// and [UnsupportedPermissionPort] on other platforms.
class PermissionsAdapter implements PermissionPort {
  PermissionsAdapter({
    PermissionPort? macos,
    PermissionPort? windows,
    PermissionPort? fallback,
    bool? isMacOs,
    bool? isWindows,
  }) : _delegate = _selectDelegate(
         macos: macos,
         windows: windows,
         fallback: fallback,
         isMacOs: isMacOs ?? Platform.isMacOS,
         isWindows: isWindows ?? Platform.isWindows,
       );

  final PermissionPort _delegate;

  static PermissionPort _selectDelegate({
    PermissionPort? macos,
    PermissionPort? windows,
    PermissionPort? fallback,
    required bool isMacOs,
    required bool isWindows,
  }) {
    if (isMacOs) return macos ?? MacOsPermissionAdapter();
    if (isWindows) return windows ?? WindowsPermissionAdapter();
    return fallback ?? const UnsupportedPermissionPort();
  }

  @override
  Future<PermissionStatus> check(DesktopPermission permission) =>
      _delegate.check(permission);

  @override
  Future<PermissionStatus> request(DesktopPermission permission) =>
      _delegate.request(permission);

  @override
  Future<bool> openSettings(DesktopPermission permission) =>
      _delegate.openSettings(permission);
}
