import 'dart:io';

import '../permissions/macos.dart';
import '../permissions/permissions.dart';
import '../permissions/windows.dart';

/// Platform-selecting [OsPermissions] that delegates to
/// [MacOsPermissionAdapter] on macOS, [WindowsPermissionAdapter] on Windows,
/// and [UnsupportedOsPermissions] on other platforms.
class OsPermissionsAdapter implements OsPermissions {
  OsPermissionsAdapter({
    OsPermissions? macos,
    OsPermissions? windows,
    OsPermissions? fallback,
    bool? isMacOs,
    bool? isWindows,
  }) : _delegate = _selectDelegate(
         macos: macos,
         windows: windows,
         fallback: fallback,
         isMacOs: isMacOs ?? Platform.isMacOS,
         isWindows: isWindows ?? Platform.isWindows,
       );

  final OsPermissions _delegate;

  static OsPermissions _selectDelegate({
    OsPermissions? macos,
    OsPermissions? windows,
    OsPermissions? fallback,
    required bool isMacOs,
    required bool isWindows,
  }) {
    if (isMacOs) return macos ?? MacOsPermissionAdapter();
    if (isWindows) return windows ?? WindowsPermissionAdapter();
    return fallback ?? const UnsupportedOsPermissions();
  }

  @override
  Future<OsPermissionStatus> check(OsPermission permission) =>
      _delegate.check(permission);

  @override
  Future<OsPermissionStatus> request(OsPermission permission) =>
      _delegate.request(permission);

  @override
  Future<bool> openSettings(OsPermission permission) =>
      _delegate.openSettings(permission);
}
