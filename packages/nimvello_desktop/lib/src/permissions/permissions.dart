/// Permissions of the operating system (microphone, accessibility and input
/// monitoring) and deep links to their settings.
///
/// These are not the roles and permissions of the signed-in user, which
/// `Nimvello.permission` answers.
library;

/// What the operating system can allow an app to do.
enum OsPermission {
  /// Microphone / audio capture permission.
  microphone,

  /// OS accessibility / assistive control permission (required on macOS for
  /// global shortcuts, synthetic paste/typing, and secure-field detection).
  accessibility,

  /// Low-level input event monitoring permission (global keystroke/event
  /// observation on macOS).
  inputMonitoring,
}

/// Authorization status of an [OsPermission].
enum OsPermissionStatus {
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

/// Convenience helpers on [OsPermissionStatus].
extension OsPermissionStatusX on OsPermissionStatus {
  /// Whether the permission is currently granted.
  bool get isGranted => this == OsPermissionStatus.granted;
}

/// The operating system could not be asked, or did not open its settings.
class OsPermissionException implements Exception {
  const OsPermissionException(this.permission, {this.cause});

  final OsPermission permission;

  /// The platform error, if there was one. For logs.
  final Object? cause;

  @override
  String toString() =>
      'OsPermissionException(${permission.name}${cause == null ? '' : ': $cause'})';
}

/// Checks, requests and deep-links the permissions of the operating system.
///
/// Each method throws an [OsPermissionException] when the platform call fails.
/// A platform without the permission is not a failure.
abstract interface class OsPermissions {
  /// The current status of [permission], without prompting the user.
  Future<OsPermissionStatus> check(OsPermission permission);

  /// Requests [permission] from the OS if supported and returns the resulting
  /// status.
  Future<OsPermissionStatus> request(OsPermission permission);

  /// Opens the OS settings pane for [permission]. `false` when this platform
  /// has none.
  Future<bool> openSettings(OsPermission permission);
}

/// What is built from the methods of [OsPermissions].
extension OsPermissionsX on OsPermissions {
  /// Checks all [permissions] (defaults to every [OsPermission]).
  Future<Map<OsPermission, OsPermissionStatus>> checkAll([
    Iterable<OsPermission> permissions = OsPermission.values,
  ]) async {
    final results = <OsPermission, OsPermissionStatus>{};
    for (final permission in permissions) {
      results[permission] = await check(permission);
    }
    return Map.unmodifiable(results);
  }

  /// Requests [permission] and, when the result is
  /// [OsPermissionStatus.denied], opens its settings pane.
  ///
  /// Settings that don't open throw an [OsPermissionException], so the caller
  /// does not get the `denied` status. To keep it, call [OsPermissions.request]
  /// and [OsPermissions.openSettings] yourself.
  Future<OsPermissionStatus> requestOrOpenSettings(
    OsPermission permission,
  ) async {
    final status = await request(permission);
    if (status == OsPermissionStatus.denied) await openSettings(permission);
    return status;
  }
}

/// The [OsPermissions] of platforms without these permissions (mobile, web and
/// Linux).
class UnsupportedOsPermissions implements OsPermissions {
  const UnsupportedOsPermissions();

  @override
  Future<OsPermissionStatus> check(OsPermission permission) async =>
      OsPermissionStatus.unsupported;

  @override
  Future<OsPermissionStatus> request(OsPermission permission) async =>
      OsPermissionStatus.unsupported;

  @override
  Future<bool> openSettings(OsPermission permission) async => false;
}
