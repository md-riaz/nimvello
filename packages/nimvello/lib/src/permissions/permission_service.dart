import 'package:nimvello_auth/nimvello_auth.dart';

/// What the current user may do: the roles and permission strings the server
/// gave them. A check never fails; without a user it answers `false`. UI
/// gating only, the backend still enforces access.
///
/// Reads are observable, so an `Obx` that calls them rebuilds when the answer
/// may have changed.
///
/// Permissions of the operating system, such as the microphone, are not these;
/// on desktop see `NimvelloDesktop.osPermissions` of `nimvello_desktop`.
abstract interface class PermissionService {
  bool can(String permission);

  bool cannot(String permission);

  bool hasRole(String role);

  bool hasAnyRole(Iterable<String> roles);

  bool hasAllPermissions(Iterable<String> permissions);
}

/// The [PermissionService] that `Nimvello.boot` registers: it reads the user of
/// [auth].
class AuthPermissionService implements PermissionService {
  final AuthService auth;
  final bool Function(Authenticatable user, String permission)? _resolver;

  AuthPermissionService({
    required this.auth,
    bool Function(Authenticatable user, String permission)? permissionResolver,
  }) : _resolver = permissionResolver;

  /// Uses [AuthConfig.permissionResolver] when configured; otherwise
  /// checks whether [permission] appears in [Authenticatable.permissions].
  @override
  bool can(String permission) {
    final user = auth.currentUser.value;
    if (user == null) return false;
    final resolver = _resolver;
    if (resolver != null) return resolver(user, permission);
    return user.permissions.contains(permission);
  }

  @override
  bool cannot(String permission) => !can(permission);

  @override
  bool hasRole(String role) =>
      auth.currentUser.value?.roles.contains(role) ?? false;

  @override
  bool hasAnyRole(Iterable<String> roles) => roles.any(hasRole);

  @override
  bool hasAllPermissions(Iterable<String> permissions) =>
      permissions.every(can);
}
