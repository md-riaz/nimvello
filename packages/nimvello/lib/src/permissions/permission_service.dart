import 'package:get/get.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

class PermissionService extends GetxService {
  final AuthService auth;
  final bool Function(Authenticatable user, String permission)? _resolver;

  PermissionService({
    required this.auth,
    bool Function(Authenticatable user, String permission)? permissionResolver,
  }) : _resolver = permissionResolver;

  /// Returns true if the current user may perform [permission].
  ///
  /// Uses [AuthConfig.permissionResolver] when configured; otherwise
  /// checks whether [permission] appears in [Authenticatable.permissions].
  bool can(String permission) {
    final user = auth.currentUser.value;
    if (user == null) return false;
    final resolver = _resolver;
    if (resolver != null) return resolver(user, permission);
    return user.permissions.contains(permission);
  }

  bool cannot(String permission) => !can(permission);

  bool hasRole(String role) =>
      auth.currentUser.value?.roles.contains(role) ?? false;

  bool hasAnyRole(Iterable<String> roles) => roles.any(hasRole);

  bool hasAllPermissions(Iterable<String> permissions) =>
      permissions.every(can);
}
