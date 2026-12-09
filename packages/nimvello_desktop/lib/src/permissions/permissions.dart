/// Platform-neutral contracts and facade for desktop OS permissions
/// (microphone, accessibility, and input monitoring) plus OS settings
/// deep-linking.
library;

/// Desktop OS permissions managed by [DesktopPermissions].
enum DesktopPermission {
  /// Microphone / audio capture permission.
  microphone,

  /// OS accessibility / assistive control permission (required on macOS for
  /// global shortcuts, synthetic paste/typing, and secure-field detection).
  accessibility,

  /// Low-level input event monitoring permission (global keystroke/event
  /// observation on macOS).
  inputMonitoring,
}

/// Authorization status of a [DesktopPermission].
enum PermissionStatus {
  /// Access is granted by the OS.
  granted,

  /// Access was denied by the user or OS privacy settings.
  denied,

  /// The user has not yet been prompted for this permission.
  notDetermined,

  /// Access is restricted by system policy (e.g. MDM or parental controls).
  restricted,

  /// The permission or platform integration is unavailable on this platform.
  unsupported,
}

/// Convenience helpers on [PermissionStatus].
extension PermissionStatusX on PermissionStatus {
  /// Whether the permission is currently granted.
  bool get isGranted => this == PermissionStatus.granted;
}

/// The platform seam for checking, requesting, and deep-linking desktop OS
/// permissions.
abstract interface class PermissionPort {
  /// Checks the current status of [permission] without prompting the user.
  Future<PermissionStatus> check(DesktopPermission permission);

  /// Requests [permission] from the OS if supported and returns the resulting
  /// status.
  Future<PermissionStatus> request(DesktopPermission permission);

  /// Opens the relevant OS privacy or accessibility settings pane for
  /// [permission], returning `true` if the OS accepted the launch request.
  Future<bool> openSettings(DesktopPermission permission);
}

/// A no-op [PermissionPort] used on unsupported platforms (mobile, web, or
/// Linux where desktop permission APIs are unavailable).
class UnsupportedPermissionPort implements PermissionPort {
  const UnsupportedPermissionPort();

  @override
  Future<PermissionStatus> check(DesktopPermission permission) async =>
      PermissionStatus.unsupported;

  @override
  Future<PermissionStatus> request(DesktopPermission permission) async =>
      PermissionStatus.unsupported;

  @override
  Future<bool> openSettings(DesktopPermission permission) async => false;
}

/// Unified desktop OS permissions facade wrapping a [PermissionPort].
class DesktopPermissions {
  const DesktopPermissions({required this._port});

  final PermissionPort _port;

  /// Checks the current authorization status of [permission].
  Future<PermissionStatus> check(DesktopPermission permission) =>
      _port.check(permission);

  /// Checks all [permissions] (defaults to every [DesktopPermission]).
  Future<Map<DesktopPermission, PermissionStatus>> checkAll([
    Iterable<DesktopPermission> permissions = DesktopPermission.values,
  ]) async {
    final results = <DesktopPermission, PermissionStatus>{};
    for (final permission in permissions) {
      results[permission] = await check(permission);
    }
    return Map.unmodifiable(results);
  }

  /// Requests [permission] from the OS.
  ///
  /// When [openSettingsIfDenied] is `true` and the resulting status is
  /// [PermissionStatus.denied], opens the relevant OS settings pane
  /// automatically.
  Future<PermissionStatus> request(
    DesktopPermission permission, {
    bool openSettingsIfDenied = false,
  }) async {
    final status = await _port.request(permission);
    if (openSettingsIfDenied && status == PermissionStatus.denied) {
      await openSettings(permission);
    }
    return status;
  }

  /// Opens the OS privacy or accessibility settings pane for [permission].
  Future<bool> openSettings(DesktopPermission permission) =>
      _port.openSettings(permission);
}
