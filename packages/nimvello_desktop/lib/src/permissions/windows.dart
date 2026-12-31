import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' as win32;

import 'permissions.dart';

/// Registry hives inspected by [WindowsPermissionAdapter].
enum WindowsRegistryHive {
  /// `HKEY_LOCAL_MACHINE`
  localMachine,

  /// `HKEY_CURRENT_USER`
  currentUser,
}

/// Low-level Windows OS operations used by [WindowsPermissionAdapter].
abstract interface class WindowsPermissionDriver {
  /// Reads a `REG_SZ` / `REG_EXPAND_SZ` string value from the Windows registry,
  /// or returns `null` when the key or value is absent. Throws when the registry
  /// cannot be read.
  String? readRegistryString(
    WindowsRegistryHive hive,
    String subKey,
    String valueName,
  );

  /// Launches a Windows `ms-settings:` URI via `ShellExecuteW`.
  bool openSettingsUri(String uri);
}

/// [OsPermissions] for Windows using Win32 Registry CapabilityAccessManager
/// checks and `ms-settings:` deep-links.
///
/// - **Microphone**: inspects Windows Privacy ConsentStore registry entries
///   (`HKLM` device-wide toggle, `HKCU` user toggle, and `HKCU\...\NonPackaged`
///   desktop app toggle).
/// - **Accessibility** & **Input Monitoring**: Windows does not gate standard
///   desktop apps behind per-app OS consent prompts for UI Automation,
///   synthetic input, or keyboard/input hooks, so checks report
///   [OsPermissionStatus.granted].
/// - **Settings deep-links**: opens the corresponding `ms-settings:` page via
///   `ShellExecuteW`.
class WindowsPermissionAdapter implements OsPermissions {
  WindowsPermissionAdapter({
    WindowsPermissionDriver? driver,
    this._isWindowsOverride,
  }) : _driver = driver ?? const Win32PermissionDriver();

  static const _microphoneConsentSubKey =
      r'SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone';
  static const _nonPackagedMicrophoneConsentSubKey =
      r'SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged';

  /// Windows Settings URI for microphone privacy.
  static const microphoneSettingsUri = 'ms-settings:privacy-microphone';

  /// Windows Settings URI for accessibility (Ease of Access).
  static const accessibilitySettingsUri = 'ms-settings:easeofaccess';

  /// Windows Settings URI for privacy settings.
  static const inputMonitoringSettingsUri = 'ms-settings:privacy';

  final WindowsPermissionDriver _driver;
  final bool? _isWindowsOverride;

  bool get _isWindows => _isWindowsOverride ?? Platform.isWindows;

  @override
  Future<OsPermissionStatus> check(OsPermission permission) async {
    if (!_isWindows) {
      return OsPermissionStatus.unsupported;
    }
    return switch (permission) {
      OsPermission.microphone => _checkMicrophone(),
      // Windows does not gate accessibility or input monitoring behind a TCC
      // consent prompt for standard desktop processes.
      OsPermission.accessibility => OsPermissionStatus.granted,
      OsPermission.inputMonitoring => OsPermissionStatus.granted,
    };
  }

  @override
  Future<OsPermissionStatus> request(OsPermission permission) {
    // Win32 desktop apps cannot trigger a modal privacy prompt; re-check the
    // current Windows privacy state instead.
    return check(permission);
  }

  @override
  Future<bool> openSettings(OsPermission permission) async {
    if (!_isWindows) return false;
    final uri = switch (permission) {
      OsPermission.microphone => microphoneSettingsUri,
      OsPermission.accessibility => accessibilitySettingsUri,
      OsPermission.inputMonitoring => inputMonitoringSettingsUri,
    };
    final bool opened;
    try {
      opened = _driver.openSettingsUri(uri);
    } on Object catch (error, stackTrace) {
      _fail(permission, error, stackTrace);
    }
    if (!opened) throw OsPermissionException(permission);
    return true;
  }

  Never _fail(OsPermission permission, Object error, StackTrace stackTrace) =>
      Error.throwWithStackTrace(
        OsPermissionException(permission, cause: error),
        stackTrace,
      );

  OsPermissionStatus _checkMicrophone() {
    try {
      final values = <String?>[
        _driver.readRegistryString(
          WindowsRegistryHive.localMachine,
          _microphoneConsentSubKey,
          'Value',
        ),
        _driver.readRegistryString(
          WindowsRegistryHive.currentUser,
          _microphoneConsentSubKey,
          'Value',
        ),
        _driver.readRegistryString(
          WindowsRegistryHive.currentUser,
          _nonPackagedMicrophoneConsentSubKey,
          'Value',
        ),
      ];
      for (final value in values) {
        if (value != null && value.trim().toLowerCase() == 'deny') {
          return OsPermissionStatus.denied;
        }
      }
      return OsPermissionStatus.granted;
    } on Object catch (error, stackTrace) {
      _fail(OsPermission.microphone, error, stackTrace);
    }
  }
}

/// The [WindowsPermissionDriver] over the Win32 API.
///
/// Not exported: tests replace the registry functions to run it on any host.
class Win32PermissionDriver implements WindowsPermissionDriver {
  const Win32PermissionDriver({
    this._openKey = win32.RegOpenKeyEx,
    this._queryValue = win32.RegQueryValueEx,
    this._closeKey = win32.RegCloseKey,
  });

  final win32.WIN32_ERROR Function(
    win32.HKEY,
    win32.PCWSTR?,
    int?,
    win32.REG_SAM_FLAGS,
    Pointer<Pointer>,
  )
  _openKey;
  final win32.WIN32_ERROR Function(
    win32.HKEY,
    win32.PCWSTR?,
    Pointer<Uint32>?,
    Pointer<Uint8>?,
    Pointer<Uint32>?,
  )
  _queryValue;
  final win32.WIN32_ERROR Function(win32.HKEY) _closeKey;

  /// Whether [status] says the key or value does not exist. Any other failure
  /// throws, so that it is not read as an absent value.
  static bool _isAbsent(win32.WIN32_ERROR status) {
    if (status == win32.ERROR_SUCCESS) return false;
    if (status == win32.ERROR_FILE_NOT_FOUND ||
        status == win32.ERROR_PATH_NOT_FOUND) {
      return true;
    }
    throw win32.WindowsException(status.toHRESULT());
  }

  @override
  String? readRegistryString(
    WindowsRegistryHive hive,
    String subKey,
    String valueName,
  ) {
    final rootKey = switch (hive) {
      WindowsRegistryHive.localMachine => win32.HKEY_LOCAL_MACHINE,
      WindowsRegistryHive.currentUser => win32.HKEY_CURRENT_USER,
    };
    return using((arena) {
      final keyPtr = arena<Pointer>();
      final subKeyPtr = win32.PCWSTR(subKey.toNativeUtf16(allocator: arena));
      final openStatus = _openKey(
        rootKey,
        subKeyPtr,
        0,
        win32.KEY_READ,
        keyPtr,
      );
      if (_isAbsent(openStatus)) return null;

      final hKey = win32.HKEY(keyPtr.value);
      try {
        final valuePtr = win32.PCWSTR(
          valueName.toNativeUtf16(allocator: arena),
        );
        final typePtr = arena<Uint32>();
        final sizePtr = arena<Uint32>();
        final querySizeStatus = _queryValue(
          hKey,
          valuePtr,
          typePtr,
          nullptr,
          sizePtr,
        );
        if (_isAbsent(querySizeStatus) || sizePtr.value == 0) {
          return null;
        }
        final type = win32.REG_VALUE_TYPE(typePtr.value);
        if (type != win32.REG_SZ && type != win32.REG_EXPAND_SZ) {
          return null;
        }

        final buffer = arena<Uint8>(sizePtr.value);
        final queryDataStatus = _queryValue(
          hKey,
          valuePtr,
          typePtr,
          buffer,
          sizePtr,
        );
        if (_isAbsent(queryDataStatus)) return null;
        final codeUnits = sizePtr.value ~/ 2;
        if (codeUnits == 0) return '';
        final raw = win32
            .PCWSTR(buffer.cast<Utf16>())
            .toDartString(length: codeUnits);
        return raw.replaceAll('\x00', '');
      } finally {
        _closeKey(hKey);
      }
    });
  }

  @override
  bool openSettingsUri(String uri) {
    return using((arena) {
      final operation = win32.PCWSTR('open'.toNativeUtf16(allocator: arena));
      final target = win32.PCWSTR(uri.toNativeUtf16(allocator: arena));
      final result = win32.ShellExecute(
        null,
        operation,
        target,
        null,
        null,
        win32.SW_SHOWNORMAL,
      );
      // ShellExecute returns an HINSTANCE > 32 on success per Win32 docs.
      return result.address > 32;
    });
  }
}
