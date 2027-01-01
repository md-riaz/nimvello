import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';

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
